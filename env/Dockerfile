# rb run image: EmbodiSteer (arXiv 2606.12965) reproduction → target servers H100 (driver 565.57.01, CUDA <= 12.7) and A100 (driver 570.133.07)
# base  : junwha/ddiff-base:cu12.4.1-py3.10-torch-251214  (python 3.10 / torch 2.9.0+cu126 (base CUDA 12.4.1))
# format: same as vd_jepa/env/Dockerfile (ref div_prf)
# move  : ddiff diff junwha/ddiff-base:cu12.4.1-py3.10-torch-251214 parksol/rb:embody_v0  →  폐쇄망: ddiff load <tar>  (두 서버의 base 이미지 ID가 같아야 함)
# rules : no ENV, no caches in layers, base torch stack pinned (constraints-base.txt). Context = env/ after `bash env/prepare_context.sh` (no network for code).
# torch : official pin is torch 2.7.1+cu128; cu128 wheels need driver >= 570 → unusable on the H100 server (565 / CUDA 12.7).
#         We keep the base torch 2.9.0+cu126 (README "torch 결정"). Code ROOT is NOT baked in (mounted at run); the two pinned forks are (editable, /opt/embodisteer/third_party).
FROM junwha/ddiff-base:cu12.4.1-py3.10-torch-251214
WORKDIR /workspace
RUN bash -c uv_init_torch2.9.0
# SAPIEN/ManiSkill headless render (Vulkan + EGL), opencv (libgl1/glib/libsm/libxext/libxrender), video (ffmpeg),
# GitPython needs the git binary, cuRobo CUDA extensions need g++ + ninja (nvcc comes from the base CUDA 12.4.1 toolkit; checked below)
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        libvulkan1 libegl1 libgl1 libglib2.0-0 libsm6 libxext6 libxrender1 ffmpeg git g++ ninja-build \
        pkg-config libavformat-dev libavcodec-dev libavdevice-dev libavutil-dev libswscale-dev libswresample-dev libavfilter-dev \
    && (DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends vulkan-tools || true) \
    && rm -rf /var/lib/apt/lists/*
# NVIDIA Vulkan/EGL ICD files (from the ManiSkill fork's docker/, copied by prepare_context.sh): the container toolkit
# (NVIDIA_DRIVER_CAPABILITIES=all at `docker run`) mounts the driver libs, older toolkits (Docker 20.10 server) do not add these json files
COPY _context/vulkan/nvidia_icd.json /usr/share/vulkan/icd.d/nvidia_icd.json
COPY _context/vulkan/nvidia_layers.json /etc/vulkan/implicit_layer.d/nvidia_layers.json
COPY _context/vulkan/10_nvidia.json /usr/share/glvnd/egl_vendor.d/10_nvidia.json
# torchvision must match base torch 2.9.0+cu126 → 0.24.0+cu126 (only installed if the base image lacks it)
RUN /ddiff-base/py3.10-torch2.9.0/.venv/bin/python -c "import torchvision" 2>/dev/null \
    || uv pip install --no-cache --no-deps --python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python --index-url https://download.pytorch.org/whl/cu126 torchvision==0.24.0+cu126
RUN uv pip freeze --python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python | grep -iE '^(torch|torchvision|torchaudio|triton|nvidia-[a-z0-9-]+-cu12)==' > /workspace/constraints-base.txt \
    && cat /workspace/constraints-base.txt && grep -q '^torch==2\.9\.0' /workspace/constraints-base.txt
# numpy / Pillow are NOT taken from base (unlike vd_jepa): EmbodiSteer pins numpy==1.26.4 (zarr 2.16 / numcodecs 0.11 / numba) and Pillow==11.0.0
COPY requirements.txt constraints-sim.txt /workspace/
# av==10.0.0 has no cp310 wheel on PyPI (sdist only): it builds against the FFmpeg dev headers above and needs Cython<3.
RUN echo 'Cython==0.29.37' > /workspace/build-constraints.txt \
    && uv pip install --no-cache --build-constraint /workspace/build-constraints.txt --python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python -c /workspace/constraints-base.txt -c /workspace/constraints-sim.txt -r /workspace/requirements.txt
# pinned forks (manifest.yaml commits; .git / build / *.so / docs stripped by prepare_context.sh) at a fixed in-image path
COPY _context/third_party/maniskill /opt/embodisteer/third_party/maniskill
COPY _context/third_party/curobo /opt/embodisteer/third_party/curobo
RUN uv pip install --no-cache --no-deps --no-build-isolation --python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python -e /opt/embodisteer/third_party/maniskill
# cuRobo: compile against the installed torch 2.9.0 (official: --no-build-isolation). Arch 8.0 = A100, 9.0(+PTX) = H100, 8.9 = build server RTX 4090 (smoke).
# no .git in the copy → setuptools_scm gets the version of the working env (0.0.post1.dev68) via PRETEND_VERSION
RUN test -x /usr/local/cuda/bin/nvcc || { echo "Error: base image has no /usr/local/cuda/bin/nvcc (see README: cuRobo 빌드)" >&2; exit 1; }; \
    /usr/local/cuda/bin/nvcc --version | tail -2 \
    && cd /opt/embodisteer/third_party/curobo \
    && TORCH_CUDA_ARCH_LIST="8.0;8.9;9.0+PTX" CUDA_HOME=/usr/local/cuda MAX_JOBS=8 SETUPTOOLS_SCM_PRETEND_VERSION_FOR_NVIDIA_CUROBO=0.0.post1.dev68 \
       uv pip install --no-cache --no-deps --no-build-isolation --python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python -e /opt/embodisteer/third_party/curobo \
    && ls src/curobo/curobolib/*.so \
    && rm -rf build /tmp/* /root/.cache
RUN /ddiff-base/py3.10-torch2.9.0/.venv/bin/python -c "import torch, torchvision, sapien, mani_skill, curobo, numpy; print('torch', torch.__version__, 'tv', torchvision.__version__, 'numpy', numpy.__version__, 'sapien', sapien.__version__, 'mani_skill', mani_skill.__version__)" \
    && (uv pip check --python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python || true)

# ---- Alternative (commented, NOT for the H100 server): keep the official torch major/minor but on cu126 ----
#   torch 2.7.1+cu126 / torchvision 0.22.1+cu126 exist on download.pytorch.org/whl/cu126 and run on driver 565.
#   Cost: replaces the whole base torch stack (torch + nvidia-* ≈ 3-4 GB more in the ddiff tar), cuRobo then builds against 2.7.1.
#   The official torch 2.7.1+cu128 is UNUSABLE on the H100 server (cu128 needs driver >= 570; H100 has 565 = CUDA 12.7).
# RUN uv pip install --no-cache --python /ddiff-base/py3.10-torch2.9.0/.venv/bin/python --index-url https://download.pytorch.org/whl/cu126 torch==2.7.1+cu126 torchvision==0.22.1+cu126
#   (put this BEFORE the constraints-base.txt RUN, drop the torchvision RUN above; constraints-base then pins 2.7.1 and the grep '^torch==2\.9\.0' check must change)
