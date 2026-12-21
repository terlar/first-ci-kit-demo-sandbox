desc="Matrix variants: a shared path (dev/ci/**) runs every variant"
event=pr
change() { bump dev/ci/checks.nix; }
expect=(
	'ran ^checks_tf$'
	'ran ^checks_shell$'
	'ran ^checks_docs$'
)
