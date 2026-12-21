desc="Pushing a feature branch without a PR/MR starts no pipeline"
event=branch-push
change() { bump terraform/cluster/control-plane/main.tf; }
expect=()
