Put `rmf_fixed.rviz` here.

This is the corrected RViz config referenced throughout the runbooks in
`../multirobot/` (`/floorplan` topic name, `Topic` durability set to
`Transient Local`, docks un-collapsed) -- see
`../../multirobot/rviz-map-visualization-debugging.md` for how it differs
from RViz's default config. It isn't checked into any upstream repo, so it
has to be created once and dropped in this folder; the container mounts this
whole directory to `/root/rviz_configs`.
