desc="Push to the default branch plans and deploys only the changed component"
event=push
change() { bump terraform/database/postgres/main.tf; }
expect=(
	'ran ^database_postgres_dev_plan$'
	'ran ^database_postgres_dev_deploy$'
	'ran ^database_postgres_stg_deploy$'
	'idle ^database_redis'
	'idle ^cluster_'
)
