# ==============================================================================
# Dockerfile for Symbian Foundation Code Line (FCL) Build Environment
# Platform: Symbian^3 / Symbian^4 (EKA2, Raptor / SBSv2, TOOLS2, GCCE)
# ==============================================================================

ARG BASE_IMAGE=ubuntu:18.04
FROM ${BASE_IMAGE}

LABEL maintainer="Symbian Build Team"
LABEL description="Complete build container for Symbian OS (EKA2, Raptor SBSv2, TOOLS2, GCCE)"
LABEL version="1.0"

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

# 1. Enable 32-bit architecture and install core system dependencies
RUN dpkg --add-architecture i386 && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        # Core compilation & toolchain packages
        build-essential \
        gcc-multilib \
        g++-multilib \
        make \
        bison \
        flex \
        dos2unix \
        patch \
        diffutils \
        file \
        bc \
        rsync \
        git \
        curl \
        wget \
        tar \
        gzip \
        bzip2 \
        unzip \
        zip \
        p7zip-full \
        innoextract \
        ca-certificates \
        # Python 2.7 runtime & development headers (required by Raptor / SBSv2)
        python2.7 \
        python2.7-dev \
        # Perl runtime & XML modules (required by bldmake / abld / sysdef tools)
        perl \
        libxml-simple-perl \
        libxml-dom-perl \
        # 32-bit and 64-bit developer libraries (needed for TOOLS2 & host tools)
        libc6-dev:i386 \
        libstdc++6:i386 \
        libncurses5:i386 \
        libncurses5-dev \
        libbz2-1.0:i386 \
        libbz2-dev \
        zlib1g:i386 \
        zlib1g-dev \
        libxml2:i386 \
        libxml2-dev \
        libboost-all-dev \
        # Java runtime for sysdef model validation and XML processing
        openjdk-8-jre-headless \
        # Wine for executing Windows-based toolchain utilities / installers
        wine-stable \
        && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# 2. Configure Python 2.7 as the default python & ensure wine symlink
RUN update-alternatives --install /usr/bin/python python /usr/bin/python2.7 1 && \
    update-alternatives --install /usr/bin/python2 python2 /usr/bin/python2.7 1 && \
    if [ ! -e /usr/bin/wine ] && [ -e /usr/bin/wine-stable ]; then \
        ln -sf /usr/bin/wine-stable /usr/bin/wine; \
    fi

# 3. Create libc symlink for Raptor gethost.sh auto-detection
RUN if [ -f /lib/x86_64-linux-gnu/libc.so.6 ]; then \
        ln -sf /lib/x86_64-linux-gnu/libc.so.6 /lib/libc-2.27.so; \
    fi

# 4. Prepare Symbian filesystem hierarchy & scripts
RUN mkdir -p /opt/symbian/scripts \
             /opt/symbian/toolchains/gcce \
             /epoc32/include/gcc \
             /epoc32/release/tools2/rel \
             /epoc32/release/tools2/deb \
             /epoc32/release/armv5/urel \
             /epoc32/release/armv5/udeb \
             /epoc32/tools \
             /epoc32/build \
             /epoc32/data \
             /epoc32/sbs_config \
             /workspace

# 5. Copy docker support files into temporary directory
COPY docker/ /tmp/docker_context/

# Install ARM GCCE cross-compiler (Sourcery CodeBench Lite for arm-none-symbianelf)
RUN chmod +x /tmp/docker_context/download_toolchain.sh && \
    if [ -f /tmp/docker_context/gcce-toolchain.tar.bz2 ] && \
       echo "b341215df8732fc0d39054b6946efb30ba1eea806adfe8fe299290d6d7c0ac74  /tmp/docker_context/gcce-toolchain.tar.bz2" | sha256sum -c --status 2>/dev/null; then \
        echo "[*] Using cached GCCE toolchain from host build context..." && \
        tar -xjf /tmp/docker_context/gcce-toolchain.tar.bz2 -C /opt/symbian/toolchains/gcce --strip-components=1; \
    else \
        echo "[*] Downloading GCCE cross-compiler toolchain..." && \
        /tmp/docker_context/download_toolchain.sh /tmp/gcce-toolchain.tar.bz2 && \
        tar -xjf /tmp/gcce-toolchain.tar.bz2 -C /opt/symbian/toolchains/gcce --strip-components=1 && \
        rm -f /tmp/gcce-toolchain.tar.bz2; \
    fi

# 6. Copy orchestration and wrapper scripts into container
RUN cp /tmp/docker_context/map_repositories.py /opt/symbian/scripts/map_repositories.py && \
    cp /tmp/docker_context/repository_mapping.json /opt/symbian/scripts/repository_mapping.json && \
    cp /tmp/docker_context/download_toolchain.sh /opt/symbian/scripts/download_toolchain.sh && \
    cp /tmp/docker_context/entrypoint.sh /opt/symbian/scripts/entrypoint.sh && \
    cp /tmp/docker_context/build_symbian.sh /opt/symbian/scripts/build_symbian.sh && \
    cp /tmp/docker_context/sbs /usr/local/bin/sbs && \
    cp /tmp/docker_context/bldmake /usr/local/bin/bldmake && \
    cp /tmp/docker_context/abld /usr/local/bin/abld && \
    rm -rf /tmp/docker_context && \
    chmod +x /opt/symbian/scripts/*.sh /opt/symbian/scripts/*.py /usr/local/bin/* && \
    ln -sf /opt/symbian/scripts/build_symbian.sh /usr/local/bin/symbian-build

# Set default Symbian environment variables
ENV EPOCROOT="/"
ENV SBS_HOME="/sftools/dev/build/sbsv2/raptor"
ENV SBS_SHELL="/bin/bash"
ENV SBS_GCCE441BIN="/opt/symbian/toolchains/gcce/bin"
ENV SBS_GCCE432BIN="/opt/symbian/toolchains/gcce/bin"
ENV SBS_GCCE443BIN="/opt/symbian/toolchains/gcce/bin"
ENV PATH="/usr/local/bin:${SBS_HOME}/bin:/epoc32/tools:/opt/symbian/toolchains/gcce/bin:${PATH}"

WORKDIR /workspace

ENTRYPOINT ["/opt/symbian/scripts/entrypoint.sh"]
CMD ["/bin/bash"]
