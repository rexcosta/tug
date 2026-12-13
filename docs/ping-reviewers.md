# Ping reviewers

When someone else's PR has had no activity for more than 48 hours, Tug can post a comment on it that mentions its reviewers.

## When you can ping

**Ping Reviewers…** shows in the details of a PR when:

- you are not its author,
- it had no activity for more than 48 hours at the last [refresh](refresh.md), and
- Tug has someone to mention.

Activity is the newest of: the opening of the PR, its last commit, its comments, its reviews and the comments on its code, from anyone.

## Who Tug mentions

- The people and teams that were asked for a review and haven't given it yet. Tug mentions a team as `@your-org/ios`.
- If there is no one among those, the people who already reviewed the PR.

Tug never mentions bots, the author of the PR, or you.

## Post the comment

1. Click **Ping Reviewers…**.
2. Tug shows the comment it will post, such as "Just a quick reminder about this PR, @alice @your-org/ios."
3. Click **Post Comment**, or **Cancel**.

`gh` posts the comment with your login, so it comes from you. Everyone who can see the PR can read it.

## After a ping

- The button gives way to **Pinged** and the time, such as "Pinged 5 min ago".
- You can ping the same PR again after 2 days without activity. Your ping counts as activity too.
- If GitHub doesn't answer in time, Tug shows **Ping may have been sent**. The ping counts anyway, because it may have arrived: open the PR to check.
- If the ping fails, Tug shows why, and you can try again.

Tug remembers your pings for 2 days, also when you quit it.

The ping is the only thing Tug writes to GitHub. When you run an [action](actions.md), Claude Code may write to GitHub too, if you let it.
