# Accounts

The [GitHub window](repositories.md#the-github-window) shows the repositories of one GitHub user or organization at a time. Choose it in the menu at the top of the sidebar.

## Choose an account

The menu lists:

- your own account: the one `gh` is logged in to
- the organizations you belong to
- the accounts you added

The first time, Tug shows your first organization, or your own account if you have none. After that, it opens on the account you chose last.

When you choose another account, Tug shows what it last read for it, if anything, and reads it again from GitHub.

## Add an account

You can show any user or organization that your login can read, such as an open source project.

1. Open the menu at the top of the sidebar, and choose **Add Account…**.
2. Type the name of the user or organization, such as `octocat`, and click **Add**.

Tug checks the name with GitHub, and then shows the account. Case doesn't matter, and an `@` in front is left out: Tug uses GitHub's spelling. If GitHub has no account with that name, Tug says so.

To remove an account you added, choose it, then open the menu again and choose **Remove** followed by its name. Your own account and your organizations always stay.

## What an account shows

Tug shows the repositories that the account owns, apart from archived ones. A user's own forks are among them. Private repositories show only if your login can read them.

Each account has its own [pins](repositories.md#pin-a-repository).
