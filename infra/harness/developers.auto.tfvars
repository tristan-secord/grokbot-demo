# Developers who get an anthropic-key-<slug> Secret Manager secret (see RUNBOOK.md).
# One line per developer: slug = "user:<their Google account>". Adding or removing a
# developer is a pull request against this file. Never put a key in this file.
anthropic_key_people = {
  # PLACEHOLDER: Tristan replaces this with his Google account, e.g. "user:tristan@example.com",
  # before running plan. Until then `terraform plan` fails the variable's validation.
  tristan = "user:REPLACE-WITH-TRISTANS-GOOGLE-ACCOUNT"
}
