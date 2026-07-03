# jetracer_fleet_rmf

Single Dockerized workspace that consolidates everything the `multirobot`
project needed manually assembled in a bare WSL2 instance (`~/ff_ws` +
`~/ff_venv`) into one `docker compose up`. This repo is standalone -- clone
it and `docker compose up --build` works with nothing else checked out.

For the *why* behind this architecture (Humble robots + Jazzy RMF core over
Zenoh, no forked code) and the full validated two-robot results, see the
`multirobot` project this was consolidated from -- `jetracer-fleet-
achievement-report.md` is the capstone doc there. This repo's `docker-
compose.yml` is modelled on `jetracer_remote_machine`'s Docker + WSLg setup.

## What's in the image

- `osrf/ros:jazzy-desktop-full-noble` base (full desktop, so RViz works)
- `ros-jazzy-rmf-dev` (Open-RMF core, apt) + `ros-jazzy-rmw-cyclonedds-cpp`
- `/opt/ff_venv` -- a `--system-site-packages` venv with the Python deps
  `free_fleet_adapter` needs and that aren't apt packages
  (`eclipse-zenoh==1.5.0`, `pycdr2`, `rosbags`, `nudged`)
- `/ros2_ws` -- a colcon workspace, source in `/ros2_ws/src`

## Source layout

| Package | Where it comes from | Portable by default? |
|---|---|---|
| `free_fleet` | `git clone` from `open-rmf/free_fleet` (branch `main`), baked into the image at build time | Yes |
| `rmf_demos` | `git clone` from `open-rmf/rmf_demos`, pinned to tag `2.3.0`, baked into the image at build time (minus `rmf_demos_gz` -- see Notes) | Yes |
| `jetracer_fleet` | Vendored directly in this repo at [`src/jetracer_fleet`](src/jetracer_fleet), bind-mounted live into the container | Yes |

Nothing here assumes a sibling checkout exists. `jetracer_fleet` is this
project's own package (map, fleet config, launch files), so it lives in this
repo rather than being pulled from anywhere else.

### Building against a local checkout instead

If you're actively developing `free_fleet` or `rmf_demos` themselves (e.g.
against the `multirobot` checkout this was consolidated from) and want the
container to build your exact local files instead of the cloned copies:

```bash
cp docker-compose.override.yml.example docker-compose.override.yml
# edit the host paths in docker-compose.override.yml to match your machine
```

`docker-compose.override.yml` is gitignored -- it's a this-machine-only
convenience, never required for `docker compose up` to work.

The container's `entrypoint.sh` runs `colcon build --symlink-install` on
every start, so it picks up whatever's mounted (incrementally -- the build
cache lives in named volumes `ff_build`/`ff_install`/`ff_log`, so this is
fast after the first run).

## Usage

```bash
docker compose up --build
```

RViz and other GUI windows render on the host via WSLg (`DISPLAY`/
`WAYLAND_DISPLAY`/`/mnt/wslg` passed through; native-Ubuntu users will need
to adjust these for their own display server).

Open a shell in the running container for the actual RMF/fleet-adapter
commands:

```bash
docker exec -it jetracer_fleet_rmf bash
```

Every shell in the container already has ROS, `/opt/ff_venv`, and the
workspace sourced (baked into `.bashrc`), so the runbook commands from
`multirobot` (bringing up RMF core, starting the fleet adapter, dispatching
tasks) work unmodified from here -- just without the manual `source
~/ff_venv/bin/activate` / `source ~/ff_ws/install/setup.bash` steps those
docs describe, since this image does that for you.

Two things still need a one-time edit, since they're deployment-specific and
not something this repo can know in advance:

- The real router IP in
  `src/jetracer_fleet/config/zenoh/jetracer_fleet_adapter_zenoh_config.json5`
  (`tcp/<ROUTER_IP>:7447`) -- edit it directly here, it's mounted live into
  the container.
- Drop `rmf_fixed.rviz` into `./rviz_configs/` (see
  [`rviz_configs/README.md`](rviz_configs/README.md)) -- mounted to
  `/root/rviz_configs/rmf_fixed.rviz` in the container.

`ROS_DOMAIN_ID` defaults to `55` via `.env`; change it there if it needs to
differ on your network.

## Notes

- `network_mode: host` + `privileged: true` mirror `jetracer_remote_machine`
  -- needed for Zenoh multicast scouting / router discovery and WSLg's GUI
  sockets to work without extra plumbing.
- This container is the Jazzy fleet-adapter/RMF-core side only. It talks
  Zenoh as a *client* (the `eclipse-zenoh` Python package in `/opt/ff_venv`)
  -- it does not run its own `zenoh-bridge-ros2dds`. That binary belongs on
  or near the robots and at the router, neither of which this repo owns.
- `rmf_demos_gz` (Gazebo Harmonic simulation launch files) is deliberately
  dropped -- it pulls in a full Gazebo build (`gz_sim_vendor`,
  `ros_gz_bridge`) that was never part of the original real-robot setup
  either. `colcon build` is run with `--packages-skip rmf_demos_gz`
  everywhere so this stays true even if you override `rmf_demos` with a
  local checkout that still has the directory.
