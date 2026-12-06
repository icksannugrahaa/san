# Community SanBots

Teams of SanBots people share, ready to import in SAN (SanBots › Team › Import, or the
Community section under « Hire a Sandroid »). Each file is a `.sanbots.json` exported from SAN.

## Share yours

1. In SAN, right-click one of your SanBots › Export the team (or Export).
2. Put the file here, named like `my-team.sanbots.json` (lowercase, dashes).
3. Add it to `index.json`: its `file`, a `name`, a `description` (`en`, and `fr` if you like),
   your GitHub `author` name and a few `tags`.
4. Run `python3 scripts/community-san-bots.py --write` (it fills the count and the faces), then
   `python3 scripts/community-san-bots.py` (the check CI runs), and open a pull request.

## The rules

- No secret, token or key, and no path from your computer: the check refuses them.
- No repository: the person who imports a code Sandroid picks theirs.
- Nothing autonomous: shared SanBots always ask first. SAN imports them **off**, and nothing is
  posted, pushed or closed without a click.
- 1 to 12 SanBots per file, instructions of 20 to 8000 characters.
- A Sandroid's instructions are read by an AI model: write what it should do, plainly. A file that
  tries to make a Sandroid do something its name and description don't say is refused.
