desc="PR touching two stacks runs exactly their union"
event=pr
change() {
	bump terraform/database/redis/main.tf
	bump terraform/security/iam/main.tf
}
expect=(
	'ran ^database_redis_(dev|stg)_plan$'
	'ran ^security_iam_(dev|stg)_plan$'
	'idle ^database_postgres'
	'idle ^security_certs'
	'idle ^cluster_'
)
