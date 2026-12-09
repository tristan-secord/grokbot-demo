# PREPARED, NOT APPLIED. Deny all new egress for VMs tagged harness-test (priority 100 beats default allow-egress at 65535).
gcloud compute firewall-rules create harness-deny-egress --network=default --direction=EGRESS --action=DENY --rules=all --destination-ranges=0.0.0.0/0 --target-tags=harness-test --priority=100
# Undo:
# gcloud compute firewall-rules delete harness-deny-egress --quiet
