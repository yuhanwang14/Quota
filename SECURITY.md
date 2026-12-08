# Security

Quota has read-only access to local command-line tools and databases. It parses only quota and usage metadata, does not read credential files and does not connect to the network. When the user explicitly runs a deep refresh, the local ocx tool may query upstream for quota. Preferences and the summary cache are stored on the local machine.

## Reporting privately

Do not disclose vulnerability details in a public issue or PR. Do not attach credentials, raw databases, real conversations or usage snapshots either.

- If the repository has private vulnerability reporting enabled, submit a report under **Security → Report a vulnerability**. State the affected version or commit, the scope of the impact, and the result of reproducing the issue with synthetic data.
- If you cannot see the report button, contact the maintainer privately first to confirm how to submit.

For the steps, see [GitHub's documentation on private vulnerability reporting](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately).
