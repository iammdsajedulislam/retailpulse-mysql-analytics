# Security Policy

## Supported versions

| Version | Supported |
|---------|-----------|
| 1.x     | ✅        |

## Scope
This is an educational project with **100% synthetic data**. No real personal information is stored. Security reports are still welcome, especially about:
- SQL patterns in this repo that could teach unsafe practices (for example, SQL injection in dynamic SQL)
- Overly broad privileges in `sql/07_security/01_roles_and_users.sql`
- Credentials accidentally committed

## Reporting a vulnerability
Please **do not open a public issue**. Use GitHub's **"Report a vulnerability"** button on the *Security* tab of this repository (private vulnerability reporting). You can expect a first response within 7 days.

## Good practice when you reuse this project
- Change every example password (for example, `analyst_jane`) before deploying anywhere.
- Never grant `ALL PRIVILEGES ON *.*`. Use the least-privilege roles shown here.
- Use parameterized queries in application code. Never build SQL by concatenating strings.
