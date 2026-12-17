# syntax=docker/dockerfile:1
ARG CUDA_VERSION=12.4.1
ARG UBUNTU_VERSION=22.04

# ---------- build stage: compile strata-poly for the P100 ----------
FROM nvidia/cuda:${CUDA_VERSION}-devel-ubuntu${UBUNTU_VERSION} AS build
ARG CUDA_ARCH=60
ARG BUILD_JOBS=2
ARG POLYSTRATA_SHA=unknown
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential ninja-build git ca-certificates python3-pip \
 && rm -rf /var/lib/apt/lists/* \
 && pip3 install --no-cache-dir cmake
WORKDIR /src
COPY polystrata/ /src/

# Pascal fix: inkling2.cu calls __dp4a, which sm_60 lacks; use the repo's own emulation macro
RUN if grep -q '\b__dp4a(' engine/src/poly/inkling2.cu; then \
      sed -i 's/\b__dp4a(/STRATA_DP4A(/g' engine/src/poly/inkling2.cu \
   && sed -i '1i #include "strata/kernels/dp4a.hpp"' engine/src/poly/inkling2.cu \
   && echo "applied sm60 dp4a fix to inkling2.cu"; \
    else echo "inkling2.cu has no raw __dp4a calls; fix not needed"; fi

# STRATA_PORTABLE=ON: AVX2 baseline, so a binary built on GitHub's CPUs runs on the i5-4690
RUN cmake -G Ninja -S engine -B build -DCMAKE_BUILD_TYPE=Release -DGGML_CCACHE=OFF \
      -DSTRATA_ENABLE_CUDA=ON -DSTRATA_BUILD_TESTS=OFF \
      -DCMAKE_CUDA_ARCHITECTURES=${CUDA_ARCH} -DSTRATA_EXPERIMENTAL_SM60=ON \
      -DSTRATA_PORTABLE=ON \
 && cmake --build build --target strata-poly -j${BUILD_JOBS} \
 && mkdir -p terminal/engine-poly \
 && cp build/strata-poly terminal/engine-poly/ \
 && VER=$(grep -o 'STRATA_VERSION=[^ ]*' build/build.ninja | head -1 | tr -dc '0-9.') \
 && printf '{\n "source": "local",\n "version": "%s",\n "archs": [%s],\n "cuda_dirs": ["/usr/local/cuda/bin", "/usr/local/cuda/lib64"],\n "toolkit": 12,\n "src": "%s",\n "vision": "none",\n "vision_src": null\n}\n' \
      "${VER:-unknown}" "${CUDA_ARCH}" "$(echo ${POLYSTRATA_SHA} | cut -c1-16)" \
      > terminal/engine-poly/BUILD.json \
 && cat terminal/engine-poly/BUILD.json

# ---------- runtime stage: just the engine, the Python server, and CUDA runtime libs ----------
FROM nvidia/cuda:${CUDA_VERSION}-runtime-ubuntu${UBUNTU_VERSION} AS server
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      python3 python3-venv libgomp1 ca-certificates curl \
 && rm -rf /var/lib/apt/lists/* \
 && python3 -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir \
      numpy jinja2 regex pyyaml tqdm requests pillow psutil
COPY --from=build /src/terminal /opt/polystrata/terminal
WORKDIR /opt/polystrata/terminal
ENV PATH=/opt/venv/bin:$PATH HOME=/data/home
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=180s \
  CMD curl -fsS http://127.0.0.1:8080/health || exit 1
CMD ["python", "serve/server.py", "--engine", "strata", "--config", "/config/qwen4.json", "--port", "8080"]
