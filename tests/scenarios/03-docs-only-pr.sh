desc="PR touching only README.md runs no terraform job; only the docs check"
event=pr
change() { bump README.md; }
expect=(
	'idle _plan$'
	'idle _deploy$'
	'ran ^checks_docs$'
	'variant-skipped ^checks_tf$'
)
