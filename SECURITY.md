# Security

Found a security problem in one of Okki's tools? Please open an issue that says there is a security problem, without the exploit details, and Okki will follow up.

Every change pushed here gets:
1. a separate AI security review before the push (Okki's own rule), and
2. GitHub's free checks on every push: CodeQL code scanning and a gitleaks secret scan (see .github/workflows/security.yml), plus GitHub secret scanning with push protection.
