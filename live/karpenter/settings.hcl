locals {
  # Replace null with the older verified alias printed by ami-releases.sh.
  # Commit that starting pin before opening the promotion PR.
  ami_alias      = null
  capacity_types = ["on-demand"]
}
