# Human users of the Orca POC, one entry per person. Committed: adding or
# removing a user is a pull request against this file. Never put a secret here.
#
# Key: the user's name, lowercase letters, digits and hyphens. It is used in
# per-user resource names, e.g. the <users_name>-bot-status-updates bucket (ENG-53).
# google_account: IAM member form, "user:<Google account>".
# github_login: optional GitHub login, for later per-user setup.
#
# Today this drives the bot status updates buckets (storage.tf). It is meant to
# be reused later for emails, GCP access, VPN and other per-user setup.
developers = {
  tristan = {
    # PLACEHOLDER: Tristan replaces this with his Google account, e.g. "user:tristan@…",
    # before running plan. Until then `terraform plan` fails the variable's validation.
    google_account = "user:REPLACE-WITH-TRISTANS-GOOGLE-ACCOUNT"
    # github_login = "<GitHub login>"
  }
}
