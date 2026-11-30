# Biodes suite on Hugging Face Spaces (free CPU): the Biodes intent model (llama.cpp server) + the BioCore Shiny app
# (Biodes -> Simitall -> Bioana). Build arguments pin each piece; defaults are the current versions.
FROM rocker/r-ver:4.5.1

RUN apt-get update && apt-get install -y --no-install-recommends \
      git cmake build-essential curl ca-certificates libcurl4-openssl-dev libssl-dev libxml2-dev zlib1g-dev \
      libglpk-dev libgmp-dev libfontconfig1-dev libfreetype6-dev libpng-dev \
    && rm -rf /var/lib/apt/lists/*

# llama.cpp server, CPU build (portable: no -march=native, the Space hardware may differ from the build machine)
ARG LLAMA_REF=master
RUN git clone --depth 1 --branch ${LLAMA_REF} https://github.com/ggml-org/llama.cpp /tmp/llama.cpp \
 && cmake -S /tmp/llama.cpp -B /tmp/llama.cpp/build -DGGML_NATIVE=OFF -DLLAMA_CURL=OFF -DBUILD_SHARED_LIBS=OFF \
      -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
 && cmake --build /tmp/llama.cpp/build --target llama-server -j 4 \
 && cp /tmp/llama.cpp/build/bin/llama-server /usr/local/bin/ && rm -rf /tmp/llama.cpp

# R: the app, the design engine's needs, and the analysis engines Bioana cites (binaries from Posit Package Manager)
RUN install2.r --error --skipinstalled shiny bslib DT ggplot2 jsonlite curl remotes BiocManager zip \
      agricolae pwr lme4 lmerTest glmmTMB emmeans MASS Matrix survival coxme rrBLUP patchwork car ordinal
RUN R -q -e 'BiocManager::install(c("limma", "edgeR", "DESeq2"), ask = FALSE, update = FALSE)'

# the three packages (GITHUB_PAT build secret only needed if a repository is private)
ARG BIODES_REF=main
ARG SIMITALL_REF=main
ARG BIOANA_REF=main
RUN --mount=type=secret,id=GITHUB_PAT,mode=0444,required=false \
    export GITHUB_PAT=$(cat /run/secrets/GITHUB_PAT 2>/dev/null || true); \
    R -q -e "remotes::install_github(c('nirwan1265/BioDesignGPT@${BIODES_REF}', 'nirwan1265/simitall@${SIMITALL_REF}', 'nirwan1265/Bioana@${BIOANA_REF}'), dependencies = FALSE, upgrade = 'never')"

# the app
ARG BIOCORE_REF=main
RUN --mount=type=secret,id=GITHUB_PAT,mode=0444,required=false \
    P=$(cat /run/secrets/GITHUB_PAT 2>/dev/null || true); \
    git clone --depth 1 --branch ${BIOCORE_REF} https://${P:+$P@}github.com/nirwan1265/BioCore /opt/biocore && rm -rf /opt/biocore/.git

# the intent model and the prompt it was trained with (one Hugging Face repo per version)
ARG MODEL_REPO=nirwan1265/biodes-intent-1.5b-r2
ARG MODEL_FILE=biodes-intent-1.5b-r2-q8_0.gguf
RUN mkdir -p /models \
 && curl -fL -o /models/model.gguf https://huggingface.co/${MODEL_REPO}/resolve/main/${MODEL_FILE} \
 && curl -fL -o /models/prompt.json https://huggingface.co/${MODEL_REPO}/resolve/main/prompt.json

COPY start.sh /start.sh
RUN chmod +x /start.sh && useradd -m -u 1000 user
USER user
ENV HOME=/home/user BIODES_INTENT_URL=http://127.0.0.1:8080 BIODES_INTENT_PROMPT=/models/prompt.json \
    BIODES_MODEL_REPO=${MODEL_REPO}
EXPOSE 7860
CMD ["/start.sh"]
