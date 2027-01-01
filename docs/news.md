# News

News shows the latest items of the websites you choose, such as the blog of a programming language, the releases of a GitHub repository or a news site. You add the sources yourself: Tug comes with none.

## The News window

Open it with **News** in the toolbar of the [dashboard](dashboard.md), with ⌥⌘N, or with **News > Show News** in the menu bar.

The list on the left has **All News** and your sources, from A to Z. Select one to see its items on the right, the newest first. Each row shows:

- the title of the item, or the start of its text when it has no title, as in posts from Mastodon
- its source, and how long ago it came out
- an alarm clock when it has a [reminder](reminders.md)

Click an item to open its page in your browser.

If Tug [can't read](your-data.md#what-tug-cant-read) one of the sources in its folder, the window says so below the list.

News doesn't use your GitHub login, so it works even when `gh` isn't logged in.

## Add a source

1. Click **+**, or choose **News > Add Source…**.
2. Paste the address of a website, such as `swift.org/blog`, and click **Add**.

Tug looks for the feed of the website: the list of its latest items that many websites offer to apps.

- If the website has several feeds, Tug lists them and you choose one. The releases page of a public GitHub repository, for example, has one for its releases and one for its tags.
- If Tug finds no feed, it says so. The website may still have one: look for a link named "RSS" or "Feed" on it, and paste that address instead.
- If Tug can't read the feed, it says why. Some feeds need a login, and some websites refuse apps.

Tug reads feeds in the RSS and Atom formats, and only over `https`.

To remove a source, select it and click **−**, or right-click it and choose **Remove…**. Tug asks first. The reminders and notes that you made from its items stay.

## Unread items

A dot marks the items you haven't read. Next to each source is how many it has, and **News** in the toolbar of the dashboard shows how many there are in all. The widget [Unread News](dashboard.md#unread-news) shows which sources have any.

- An item counts as read when you open it. To change that, right-click it and choose **Mark as Read** or **Mark as Unread**.
- To mark all the items of a source, right-click the source and choose **Mark All as Read**. This works for **All News** too. **News > Mark All as Read** does the same for the one you selected.
- When you add a source, the items it already has count as read, so only what comes later is new.

## What you can do with an item

Right-click an item and choose:

- **Open in Browser** or **Copy Link**.
- **Remind Me**, and then a time: see [Set a reminder](reminders.md#set-a-reminder).
- **Make a Note**, to make a [note](notes.md) with the title and the link of the item. The Notes window opens on it.
- **Run Action**, to run one of your [actions](actions.md) on the item. For example, ask Claude Code what a new release changes for your project.

Reminders and notes keep the title and the link of the item, also when it is gone from the list.

## Refresh

Tug reads your sources every 30 minutes while it is open, also when the News window is closed. Without an internet connection, it tries again every minute. To read them now, click **Refresh** in the News window, or press ⌘R while that window is in front.

The list shows the items that each feed has now, at most the newest 1,000. When a website takes an old item out of its feed, the item leaves the list too.

If Tug can't read a source, a warning triangle shows next to it, and the items that Tug read before stay. Hold the pointer over the triangle to see why.

For what these websites can see of you, see [Your data](your-data.md#what-tug-sends).
