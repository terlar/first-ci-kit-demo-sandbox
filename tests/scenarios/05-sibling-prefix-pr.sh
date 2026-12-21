desc="A sibling directory sharing a name prefix does not trigger the component (anchoring)"
event=pr
change() { bump terraform/cluster/control-plane-extra/main.tf; }
expect=(
	'idle ^cluster_control-plane'
	'idle _plan$'
)
