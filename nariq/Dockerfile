# Strata Qwen4-NariQ engine (all experts in VRAM) for Tesla P100 (sm_60), CUDA 12.4.1 to match host driver 550.
#
# Build context = the nariq/ folder of the polystrata-pascal repo. The GitHub workflow checks the pinned fork
# of P100-Strata-Special-Kernels out into nariq/src before building; nothing is downloaded from that project
# at build time beyond that pinned checkout.
#
# Layout inside the image:
#   /opt/strata                 vendored engine tree (engine/qwen4-nariq from the fork), server in terminal/
#   /opt/strata/build/strata    the engine binary
#   /opt/nariq-tools            dense extractors (built here) for the one-time derived-file generation
ARG CUDA_VERSION=12.4.1

# ---------------------------------------------------------------- build stage
FROM nvidia/cuda:${CUDA_VERSION}-devel-ubuntu22.04 AS build
ARG BUILD_JOBS=2
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential git python3 python3-pip ca-certificates \
    && rm -rf /var/lib/apt/lists/*
# The engine needs CMake >= 3.24; Ubuntu 22.04's apt cmake is 3.22.
RUN pip3 install --no-cache-dir "cmake>=3.24,<4" ninja

COPY src/engine/qwen4-nariq /opt/strata
COPY src/qwen4-35b-a3b-nariq/tools /opt/nariq-tools
# MITNC-1.0 license of the P100-Strata-Special-Kernels repo must travel with every copy (Section 1).
COPY src/LICENSE /opt/strata/LICENSE-P100-Strata-Special-Kernels
COPY patches/extractor_ref_optional.py /tmp/extractor_ref_optional.py
RUN python3 /tmp/extractor_ref_optional.py \
        /opt/nariq-tools/nariq_extract_dense.cu /opt/nariq-tools/nariq_extract_dense_iq4nl.cu

# STRATA_PORTABLE=ON: AVX2 baseline. A native build on a GitHub runner targets that CPU (often AVX-512) and dies
# with SIGILL (exit 132) on the i5-4690. Only the `strata` target is built: the optional split engine (raw __dp4a,
# not available on sm_60) and the Inkling engines are not needed.
RUN cmake -S /opt/strata/engine -B /opt/strata/build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_CUDA_ARCHITECTURES=60 \
        -DSTRATA_ENABLE_CUDA=ON \
        -DSTRATA_EXPERIMENTAL_SM60=ON \
        -DSTRATA_GEOMETRY=q4_lite \
        -DSTRATA_NATIVE_EXPERTS=ON \
        -DSTRATA_OWN_CPU_QUANT=ON \
        -DSTRATA_Q6K_EXPERTS=ON \
        -DSTRATA_BUILD_TESTS=OFF \
        -DSTRATA_PORTABLE=ON \
        -DSTRATA_BUILD_INKLING=OFF \
        -DSTRATA_BUILD_INKLING2=OFF \
    && cmake --build /opt/strata/build --target strata -j "${BUILD_JOBS}"

RUN nvcc -O3 -arch=sm_60 -Wno-deprecated-gpu-targets \
        -o /opt/nariq-tools/nariq_extract_dense /opt/nariq-tools/nariq_extract_dense.cu \
    && nvcc -O3 -arch=sm_60 -Wno-deprecated-gpu-targets \
        -o /opt/nariq-tools/nariq_extract_dense_iq4nl /opt/nariq-tools/nariq_extract_dense_iq4nl.cu

# Keep only what runs: the binary plus any shared libraries the build produced.
RUN mkdir -p /out/build \
    && cp /opt/strata/build/strata /out/build/ \
    && find /opt/strata/build -name '*.so*' -exec cp -a {} /out/build/ \; \
    && rm -rf /opt/strata/build

# ---------------------------------------------------------------- runtime stage
FROM nvidia/cuda:${CUDA_VERSION}-runtime-ubuntu22.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        python3 python3-venv curl ca-certificates libgomp1 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /opt/strata /opt/strata
COPY --from=build /out/build /opt/strata/build
COPY --from=build /opt/nariq-tools /opt/nariq-tools

# Server + pack tools (numpy etc.), versions pinned by the engine's own requirements.txt.
RUN python3 -m venv /opt/strata/terminal/.venv \
    && /opt/strata/terminal/.venv/bin/pip install --no-cache-dir -r /opt/strata/terminal/requirements.txt

WORKDIR /opt/strata
ENV PYTHONPATH=/opt/strata/terminal \
    CUDA_DEVICE_ORDER=PCI_BUS_ID \
    LD_LIBRARY_PATH=/opt/strata/build:/usr/local/cuda/lib64
EXPOSE 8080
# Loading 11.9 GB of experts and transcoding them on the GPU takes a while: long start period.
HEALTHCHECK --interval=30s --timeout=5s --start-period=15m --retries=3 \
    CMD curl -fsS http://127.0.0.1:8080/health || exit 1
# --host 0.0.0.0: the server binds 127.0.0.1 by default, which Docker's port mapping cannot reach.
# --offline: no fetching of remote image URLs, no MCP/tool subprocesses.
ENTRYPOINT ["/opt/strata/terminal/.venv/bin/python", "terminal/serve/server.py"]
CMD ["--engine", "strata", "--config", "/config/qwen4-nariq.json", "--port", "8080", "--host", "0.0.0.0", "--offline"]
