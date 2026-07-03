#!/bin/bash
set -e

source /opt/ros/jazzy/setup.bash
source /opt/ff_venv/bin/activate
source /ros2_ws/install/setup.bash

export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
export ROS_DOMAIN_ID=${ROS_DOMAIN_ID:-55}

exec "$@"
