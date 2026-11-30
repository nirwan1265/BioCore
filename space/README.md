---
title: Biodes suite
emoji: 🌱
colorFrom: green
colorTo: indigo
sdk: docker
app_port: 7860
pinned: false
short_description: Design, simulate and analyse an experiment from one question
---

# Biodes suite

Describe an experiment in your own words. **Biodes** designs it (unit, blocks, layout, model, goal, replicates),
**Simitall** simulates data with known truth, and **Bioana** analyses it and shows what it recovered.

The analysis goal is read by the **Biodes intent model** (`nirwan1265/biodes-intent-1.5b-r2`, a fine-tuned
Qwen2.5-1.5B running on this Space's CPU with llama.cpp); every answer is checked against the design, and the
rules decide when the model is unsure or unavailable.

Source: [BioCore](https://github.com/nirwan1265/BioCore) (this app) ·
[Biodes](https://github.com/nirwan1265/BioDesignGPT) · [Simitall](https://github.com/nirwan1265/simitall) ·
[Bioana](https://github.com/nirwan1265/Bioana)

A planning aid, not a statistician. Animal and human studies need institutional review.
