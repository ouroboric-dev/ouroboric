#!/usr/bin/env bash
# Sourced by the tests of the scripts that read an umbrella's leaves.
#   group_umbrella SRC DST   copies the flat umbrella SRC to DST and moves its leaves into group folders, as the
#                            umbrella's .gitmodules then says: engine/ (odin, gleipnir, jormungandr, gungnir),
#                            libraries/ (voluspa, havamal), realms/ (the realms). The submodule names stay.
group_umbrella() {
  local src="$1" dst="$2" g n
  cp -a "$src" "$dst"
  : >"$dst/.gitmodules"
  for g in engine:odin,gleipnir,jormungandr,gungnir libraries:voluspa,havamal realms:helheim-go,midgard-react,niflheim-local,nidavellir-go; do
    for n in $(printf '%s' "${g#*:}" | tr ',' ' '); do
      [ -d "$dst/$n" ] || continue
      mkdir -p "$dst/${g%%:*}"; mv "$dst/$n" "$dst/${g%%:*}/$n"
      printf '[submodule "%s"]\n\tpath = %s/%s\n\turl = x\n' "$n" "${g%%:*}" "$n" >>"$dst/.gitmodules"
    done
  done
}
