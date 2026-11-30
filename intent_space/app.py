# Biodes intent model on a free ZeroGPU Space: question -> JSON (analysis goal, goal factors, response, missing).
# Weights and the exact training prompt come from the model repo (one repo per version).
import json, os, re

import gradio as gr
import spaces
import torch
from huggingface_hub import hf_hub_download
from transformers import AutoModelForCausalLM, AutoTokenizer

REPO = os.environ.get("MODEL_REPO", "nirwan1265/biodes-intent-1.5b-r2")
PROMPT = json.load(open(hf_hub_download(REPO, "prompt.json")))
tok = AutoTokenizer.from_pretrained(REPO, subfolder="hf")
model = AutoModelForCausalLM.from_pretrained(REPO, subfolder="hf", torch_dtype=torch.bfloat16).to("cuda")
model.eval()


def first_json(text):
    i = text.find("{")
    depth = 0
    for j in range(max(i, 0), len(text)):
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        if i >= 0 and depth == 0:
            return json.loads(text[i:j + 1])
    raise ValueError("no JSON object in the answer")


@spaces.GPU(duration=30)
def generate(question):
    msgs = [{"role": "system", "content": PROMPT["system"]}, {"role": "user", "content": question}]
    # the chat template as text, then tokenized: works whether apply_chat_template returns tensors or a dict
    text = tok.apply_chat_template(msgs, add_generation_prompt=True, tokenize=False)
    enc = tok(text, return_tensors="pt").to("cuda")
    with torch.no_grad():
        out = model.generate(**enc, max_new_tokens=PROMPT["decoding"].get("max_tokens", 700), do_sample=False,
                             pad_token_id=tok.eos_token_id)
    return tok.decode(out[0, enc["input_ids"].shape[1]:], skip_special_tokens=True)


def read_intent(question):
    question = (question or "").strip()
    if not question:
        return {"error": "empty question"}
    text = generate(question[:4000])
    try:
        ans = first_json(re.sub(r"^```(?:json)?\s*|\s*```$", "", text.strip()))
    except Exception as e:
        return {"error": str(e), "raw": text}
    ans["model"] = REPO
    ans["instructions_version"] = PROMPT.get("instructions_version")
    return ans


demo = gr.Interface(
    fn=read_intent,
    inputs=gr.Textbox(lines=4, label="Describe your experiment"),
    outputs=gr.JSON(label="What the question asks for"),
    title="Biodes intent model",
    description=("Reads what an experiment question asks for: the analysis goal (treatment effect, interaction, "
                 "time course, survival, association, ...), the factors in it and their roles. Used by Biodes "
                 "(github.com/nirwan1265/BioDesignGPT) to plan the design and the analysis."),
    examples=["Does the drought response of H3K27ac differ between two maize genotypes? ChIP-seq on leaves, well-watered vs drought.",
              "We grow 3 sorghum lines under low and high nitrogen and measure biomass.",
              "How fast do infected and mock plants wilt over 14 days?"],
    api_name="read_intent",
    flagging_mode="never",
)
demo.queue(max_size=20).launch()
