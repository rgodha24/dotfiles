# Tesser review link

If a tesser box is already up and serving the branch, `tesser share <box_id>`
prints a link (`tesser ls` finds the box) anyone in the org opens with
`tesser review`. Put it in its own collapsed block at the end of the body, with logins:

```markdown
<details>
<summary>tesser review (clickme)</summary>

tesser review https://tesser.sh/r#...

dashboard: http://<dash_box_id>.localhost:3000
org: <name>

| login                 | password   | roles                 |
| --------------------- | ---------- | --------------------- |
| `admin@<name>.test`   | `password` | `admin,editor,viewer` |
| `editor1@<name>.test` | `password` | `editor,viewer`       |

</details>
```

- Seeded throwaway logins only (`seed-org.sh <name>`). Never a real credential.
- Default 7d TTL is fine. Don't spin up a box just to get a link.
- When the box dies: `tesser share <box_id> --revoke` and drop the block.
