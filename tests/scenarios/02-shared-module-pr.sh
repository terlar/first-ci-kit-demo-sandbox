desc="PR touching the shared component module runs every plan"
event=pr
change() { bump terraform/modules/component/main.tf; }
expect=(
	'ran ^cluster_control-plane_dev_plan$'
	'ran ^security_iam_stg_plan$'
	'ran ^observability_metrics_dev_plan$'
	'idle _deploy$'
)
