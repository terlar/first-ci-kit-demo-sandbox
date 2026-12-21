desc="PR touching one component runs only that component's plan"
event=pr
change() { bump terraform/cluster/control-plane/main.tf; }
expect=(
	'ran ^cluster_control-plane_(dev|stg)_plan$'
	'idle _deploy$'
	'idle ^cluster_node-pools'
	'idle ^database_'
	'idle ^networking_'
)
