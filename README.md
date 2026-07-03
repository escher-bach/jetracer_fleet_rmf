# jetracer_fleet_rmf

Dockerized ROS 2 Jazzy workspace running Open-RMF core + `free_fleet_adapter`
+ `jetracer_fleet` (fleet config, map, launch files) for a two-jetracer fleet
(`bot1`, `bot2`) bridged over Zenoh. Real jetracers stay on ROS 2 Humble;
this container is the Jazzy-side RMF core / fleet-adapter machine only.

Run `docker compose up` from inside a real WSL2 Linux distro terminal (not
Windows-side PowerShell/Git Bash) -- GUI passthrough for RViz needs
`DISPLAY`/`WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR` and `/mnt/wslg` to exist, which
only happens inside an actual WSL2 session.

## One-time configuration

1. **Router endpoint** -- edit
   [`src/jetracer_fleet/config/zenoh/jetracer_fleet_adapter_zenoh_config.json5`](src/jetracer_fleet/config/zenoh/jetracer_fleet_adapter_zenoh_config.json5),
   `connect.endpoints`, to the real `tcp/<ROUTER_IP>:7447` of the Zenoh
   router your robots' bridges connect to. `127.0.0.1` only works if the
   router shares this container's network namespace.
2. **RViz config** -- drop a `rmf_fixed.rviz` into [`rviz_configs/`](rviz_configs/README.md)
   (`/floorplan` topic, `Transient Local` durability, docks un-collapsed).
   Mounted to `/root/rviz_configs/rmf_fixed.rviz` in the container.
3. **`ROS_DOMAIN_ID`** -- `.env`, defaults to `55`. Must match whatever the
   rest of your ROS graph uses.
4. Build and start the container:
   ```bash
   docker compose up --build -d
   docker exec -it jetracer_fleet_rmf bash
   ```
   Every shell in the container already has ROS, the fleet-adapter venv, and
   the workspace sourced -- no manual `source` steps needed before any
   command below.

## Step 1 — Humble side: verify each robot independently

`Nav2RobotAdapter`'s init blocks per-robot and raises if a robot's `tf`
never arrives -- and nothing isolates that failure to just the broken
robot. **If one robot isn't healthy when you launch the fleet adapter, it
kills every other robot's session too, not just that one.** Check both
robots separately, before touching the container, and don't continue until
both pass.

Per robot, already running on its own Jetson (not started by this repo):

1. `jetracer_ros2`'s `localization_launch.py` -- chains the motor
   driver/EKF, LiDAR + laser filter, `map_server`+`amcl`, and Nav2:
   ```bash
   ros2 launch jetracer_ros2 localization_launch.py \
     map:=<path to jetracer_map.yaml on this Jetson> use_sim_time:=false
   ```
2. That robot's `zenoh-bridge-ros2dds` client, namespaced `/bot1` (or
   `/bot2`), connected to the router.

Verify, on/against each Jetson:

```bash
ros2 run tf2_ros tf2_echo map base_footprint   # must print a live, updating transform
ros2 action list                               # expect /navigate_to_pose
```

If either fails, stop and fix that robot first.

## Step 2 — container: bring up RMF core (also launches RViz)

```bash
ros2 launch $(ros2 pkg prefix free_fleet_examples)/share/free_fleet_examples/include/rmf_common.launch.xml \
  config_file:=$(ros2 pkg prefix jetracer_fleet)/share/jetracer_fleet/maps/jetracer/jetracer.building.yaml \
  headless:=false \
  viz_config_file:=/root/rviz_configs/rmf_fixed.rviz
```

RViz should open showing the jetracer floorplan. No robot markers yet --
expected, the fleet adapter hasn't registered anything.

## Step 3 — container: start the fleet adapter

New terminal, `docker exec -it jetracer_fleet_rmf bash` again:

```bash
ros2 launch jetracer_fleet jetracer_fleet_adapter.launch.xml
```

Watch for, once per robot:

```
Finished configuring Easy Full Control adapter for fleet [jetracer_fleet]
Initializing robot [bot1]...
Adding robot [bot1] to fleet [jetracer_fleet].
Added a robot named [bot1] with participant ID [0]
Successfully added robot [bot1] to the fleet [jetracer_fleet].
Initializing robot [bot2]...
...
Successfully added robot [bot2] to the fleet [jetracer_fleet].
```

If it dies partway through `bot2`'s init, `bot1` goes down with it -- go
back to Step 1 and re-verify `bot2`.

Each robot then runs its initial parking task (`bot1` → `inventory`,
`bot2` → `diamond`, per `finishing_request: "park"` in
[`jetracer_fleet_config.yaml`](src/jetracer_fleet/config/fleet/jetracer_fleet_config.yaml)).

## Step 4 — verify in RViz

Two robot markers (`bot1` at `inventory`, `bot2` at `diamond`) should appear
at their real physical positions. Don't proceed until both are live and
tracking correctly.

## Step 5 — dispatch tasks

The map is a single lane chain
(`inventory–v3–top–v4–diamond–v6–bottom–v8–v9–door`, no alternate routes),
so any two-robot activity forces real lane-sharing -- a genuinely useful
test of traffic negotiation, not a lucky non-collision.

**Head-on contention** (send them toward each other):
```bash
ros2 run rmf_demos_tasks dispatch_go_to_place -F jetracer_fleet -R bot1 -p door
ros2 run rmf_demos_tasks dispatch_go_to_place -F jetracer_fleet -R bot2 -p inventory
```
Expect one robot to yield/wait along the shared lane, not both proceeding.

**Same-direction following**:
```bash
ros2 run rmf_demos_tasks dispatch_go_to_place -F jetracer_fleet -R bot1 -p bottom
sleep 5
ros2 run rmf_demos_tasks dispatch_go_to_place -F jetracer_fleet -R bot2 -p bottom
```
Expect a safe gap (`profile.vicinity`, 0.3m), not overlap.

**Auto-bid allocation** (no `-R` -- nearer/idle robot should get it):
```bash
ros2 run rmf_demos_tasks dispatch_patrol -p top -n 1 -st 0
```

**Simultaneous dispatch, two tasks** (should split one-per-robot):
```bash
ros2 run rmf_demos_tasks dispatch_patrol -p top -n 1 -st 0
ros2 run rmf_demos_tasks dispatch_patrol -p bottom -n 1 -st 0
```

**Cancel mid-negotiation**:
```bash
ros2 run rmf_demos_tasks cancel_task -id <task_id from a dispatch response>
```
Confirm the remaining robot's plan doesn't end up stuck or replanning into
a loop.

## Shutdown order

Ctrl+C in reverse: fleet adapter (Step 3) → RMF core/RViz (Step 2). Leave
each robot's `localization_launch.py`, zenoh bridge, and the router running
-- this repo doesn't own their lifecycle.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Fleet adapter dies initializing `bot2`, and `bot1` (already added) disappears too | `bot2` wasn't actually healthy -- re-verify Step 1 for `bot2` before relaunching |
| `Initializing robot [botN]...` but never `Added a robot` | Zenoh reachability -- confirm that robot's bridge and the router are up, and `jetracer_fleet_adapter_zenoh_config.json5`'s `connect.endpoints` matches the real router address |
| RViz never opens, or `ros2 launch` GUI-related errors | You're not running `docker compose up`/`exec` from inside a real WSL2 distro terminal -- see the note at the top |
| `Unable to find nearest charging waypoint` | The `charger:` waypoint needs a nav-graph vertex tagged `is_charger: true` in `jetracer.building.yaml` |
| Task queued but robot never moves, dispatcher logs `waypoint name for Place [X] cannot be found in the navigation graph` | That named vertex has no lane connecting it -- `building_map_generator nav` silently prunes unreachable vertices |
| Marker appears and moves in the right *shape* but offset/rotated from the real robot | `reference_coordinates` transform issue, not map scale |
| One robot never gets dispatched anything | Check fleet adapter logs for `Added a robot named [botN]...` -- if it never appeared, it's a Step 1 problem |
| Both robots stop, seemingly deadlocked on the same lane segment | Check the RMF-core terminal for traffic-negotiation warnings -- on this single-strand map this is the first real exercise of that logic, not necessarily a config typo |

## Notes on this repo's structure

- `free_fleet` (branch `main`) and `rmf_demos` (tag `2.3.0`, minus
  `rmf_demos_gz` -- see below) are cloned from GitHub at image-build time,
  so cloning this repo alone is enough to build it.
- `jetracer_fleet` is vendored directly at [`src/jetracer_fleet`](src/jetracer_fleet)
  and bind-mounted live into the container.
- `rmf_demos_gz` (Gazebo Harmonic simulation launch files) is dropped --
  this fleet runs on real hardware over Zenoh, not simulation, and that
  package pulls in a full Gazebo build (`gz_sim_vendor`, `ros_gz_bridge`)
  that was never needed. `colcon build` runs with `--packages-skip
  rmf_demos_gz` everywhere, including if `rmf_demos` is overridden with a
  local checkout that still has the directory.
- To build against local checkouts of `free_fleet`/`rmf_demos` instead of
  the cloned copies, copy `docker-compose.override.yml.example` to
  `docker-compose.override.yml` (gitignored) and fill in your paths.
- No GPU passthrough is configured -- RViz renders via Mesa software
  rasterization inside the container. Fine here: no Gazebo, no CUDA
  workload, nothing GPU-bound in this pipeline.
