---
title: BioCore literature advisor (trial)
emoji: 🌽
colorFrom: green
colorTo: gray
sdk: gradio
app_file: app.py
pinned: false
---

The BioCore literature advisor, trial version: a research question is answered from what published studies did,
using study records read from 54,000 open-access papers, with Google Gemini as the model (the user's own key).
The full advisor runs the same steps with Qwen2.5-72B on a GPU; contact the author to use it.

Data and code come from the dataset repo in `ADVISOR_DATA` (made by `advisor/export_cards.py` in BioDesignGPT).
