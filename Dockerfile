FROM osrf/ros:jazzy-desktop-full-noble

ENV DEBIAN_FRONTEND=noninteractive

# --- System packages: RMF core, build tooling, GUI (RViz) support ---
RUN apt-get update && apt-get install -y \
    nano \
    git \
    wget \
    unzip \
    curl \
    build-essential \
    python3-pip \
    python3-venv \
    python3-colcon-common-extensions \
    python3-rosdep \
    python3-vcstool \
    ros-jazzy-rmw-cyclonedds-cpp \
    ros-jazzy-rmf-dev \
    libglu1-mesa \
    mesa-utils \
    x11-apps \
    && rm -rf /var/lib/apt/lists/*

RUN rosdep init || true && rosdep update

# free_fleet_adapter talks to robots as a raw Zenoh client -- eclipse-zenoh/
# pycdr2/rosbags aren't apt packages, so they live in their own venv.
# --system-site-packages keeps rclpy (apt-installed) importable from it.
RUN python3 -m venv /opt/ff_venv --system-site-packages \
    && /opt/ff_venv/bin/pip install --no-cache-dir \
       nudged "eclipse-zenoh==1.5.0" pycdr2 rosbags

ARG FREE_FLEET_REF=main
ARG RMF_DEMOS_REF=2.3.0

RUN mkdir -p /ros2_ws/src
WORKDIR /ros2_ws/src

# free_fleet and rmf_demos are upstream repos -- cloned straight from GitHub
# so this image is self-contained (no sibling checkout required). Can be
# overridden at container runtime with a local checkout via
# docker-compose.override.yml -- see docker-compose.override.yml.example.
RUN git clone --branch "${FREE_FLEET_REF}" --depth 1 https://github.com/open-rmf/free_fleet \
    && git clone --branch "${RMF_DEMOS_REF}" --depth 1 https://github.com/open-rmf/rmf_demos

# rmf_demos_gz (Gazebo Harmonic simulation launch files) is dropped: this
# project drives real jetracers over Zenoh, not simulation, and this package
# pulls in a Gazebo build (gz_sim_vendor, ros_gz_bridge) that was never part
# of the original host setup either. Removed before rosdep/colcon ever see
# it so none of its Gazebo deps get pulled in.
RUN rm -rf rmf_demos/rmf_demos_gz

# jetracer_fleet is this project's own package, vendored directly in this
# repo (src/jetracer_fleet) rather than pulled from elsewhere. package.xml
# copied first so the rosdep layer below caches independently of source
# edits; the rest is copied in afterwards.
COPY src/jetracer_fleet/package.xml jetracer_fleet/package.xml

WORKDIR /ros2_ws
RUN rosdep install --from-paths src --ignore-src --rosdistro jazzy -y \
    && rm -rf /var/lib/apt/lists/*

COPY src/jetracer_fleet src/jetracer_fleet

RUN /bin/bash -c "source /opt/ros/jazzy/setup.bash && colcon build --symlink-install --packages-skip rmf_demos_gz"

# Global sourcing for interactive shells
RUN echo "source /opt/ros/jazzy/setup.bash" >> /root/.bashrc \
    && echo "source /opt/ff_venv/bin/activate" >> /root/.bashrc \
    && echo "source /ros2_ws/install/setup.bash" >> /root/.bashrc \
    && echo "export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp" >> /root/.bashrc \
    && echo "export ROS_DOMAIN_ID=\${ROS_DOMAIN_ID:-55}" >> /root/.bashrc

COPY entrypoint.sh /
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
CMD ["bash"]
