desc="A file several directories below a component triggers it (/** depth)"
event=pr
change() { bump terraform/networking/vpc/a/b/c/deep.tf; }
expect=(
	'ran ^networking_vpc_(dev|stg)_plan$'
	'idle ^networking_dns'
	'ran ^checks_tf$'
)
