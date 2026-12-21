desc="Matrix variants: a new **/*.sh file matches the shell variant only"
event=pr
change() {
	bump scripts/root-level.sh
	bump terraform/cluster/helper.sh
}
expect=(
	'ran ^checks_shell$'
	'variant-skipped ^checks_tf$'
	'variant-skipped ^checks_docs$'
)
