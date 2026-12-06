# Auto Settings Manager

A World of Warcraft addon that switches your **Edit Mode layout** and your **addon profiles** for you, based on rules you set up: your class, specialization, role, display resolution, aspect ratio, instance type and group type.

Works on **Retail** and **Forever** (the `_Camelot.toc` flavor).

## Using it

Open **Options → AddOns → Auto Settings Manager**, type `/asm`, or click the gear button on the minimap (drag it to move it). The page has four tabs, **Account Rules**, **Character Rules**, **Encounter Talents** and **Actions**; **Save** at the top saves all of them.

- **Account Rules** apply to every character on your account.
- **Encounter Talents** (per character and specialization; pick the spec at the top, it starts on your current one) picks a talent build for each Mythic+ dungeon in the current rotation and each raid boss of the current season. The dungeon's build is loaded when you zone in; a boss's build is loaded when you walk into the boss's area (the subzone shown above the minimap) while out of combat. Each boss's area is learned the first time you pull it; until then an area named after the boss also works. These run after your rules, so they win for talents.
- **Character Rules** apply only to the character you're logged in on; each character has its own list.
- Both rule tabs work the same way. Account rules run first, then character rules, so a character rule wins when both change the same setting.


- **New Rule** adds a rule. Each rule starts with **If**: choose a condition type, then a comparison and a value.
- **Always** (only as a rule's whole condition) makes the rule always match, and keeps its settings in place: if one of them is changed later (another layout or profile picked, different gear put on), you're asked to change it back. Other rules only re-check when your situation changes (zone, group, spec and so on).
- **+ AND** / **+ OR** next to a condition turns it into a group with another condition. Inside an AND group a condition only offers **+ OR** (and the other way round), which starts a nested group. When a group is down to one condition it turns back into a plain condition.
- **Then** lists the actions the rule runs, in order:
  - **Switch Edit Mode Layout** picks one of your Edit Mode layouts.
  - **Switch Addon Profile** picks any addon that registers its settings with AceDB-3.0, and one of its profiles.
  - **Enable Addon** / **Disable Addon** turns an installed addon on or off for the current character, like the game's AddOn list. This takes effect after a UI reload, so after applying it the addon offers to reload for you.
  - **Run Action** runs one of the actions you've built on the Actions tab.
  - **Swap Specialization** (character rules only) switches to another of your specializations in Retail, or between your primary and secondary specialization in WoW Forever once dual specialization is unlocked. It always asks first, even with Bypass Confirmation.
  - **Set Talent Build** (character rules only) loads a saved talent build for one of the character's specs; it only does anything while you're in that spec. With Furied Loadout Manager installed, its variations are listed under their loadouts and builds are applied through it; otherwise Blizzard's saved loadouts are used. If a chosen variation later goes missing (or Furied Loadout Manager isn't loaded), you're warned and the loadout it was under is loaded instead. Retail only.
  - **Equip Set** (character rules only) equips one of the character's Equipment Manager sets. The set is remembered by its ID, so renaming it doesn't break the rule.
- **Run Now** applies a rule's actions immediately, without checking its conditions. Actions on the Actions tab have their own **Run Now** too.
- **Save** stores your rules and actions. Edits aren't stored or acted on until you press it, so nothing runs while you're still building rules. If you close the Settings window with unsaved changes you can save them, discard them, or keep editing (Escape discards).
- When you save, a group inside a group with the same AND/OR is merged into its parent (`A AND (B AND C)` becomes `A AND B AND C`). Rules that were simplified are marked on the page.

### Actions tab

**New Action** adds a named action made of steps, set up like a rule's Then block (every action type except Run Action). Use it from any rule with **Run Action**; when the rule runs, the action's steps are applied in order. Actions are shared by every character. If you delete an action that rules use, those rules are flagged; the usage count only includes the account rules and the current character's rules.

Rules are checked top to bottom (account rules, then character rules), and every rule that matches runs. A rule is skipped when conditions that were already true in an earlier rule that ran mean it can't match (for example, `Class is Priest` rules out `Specialization is Rogue - Assassination`). For an OR group, every option has to be ruled out. When two matching rules change the same thing, the later rule wins.

When rules match and something would change, the addon shows a dialog listing the changes and waits for you to choose **Apply** or **Not Now**. It won't ask again about the same situation until something changes. Nothing is changed during combat; changes wait until combat ends. Tick **Bypass Confirmation** on a rule to have its changes applied without the dialog (switching specialization and reloading still ask).

`/asm check` re-checks your rules straight away. `/asm minimap` hides or shows the minimap button.

## Addon profiles

Profiles are read live from the AceDB-3.0 library at runtime, so any loaded addon that uses AceDB profiles shows up automatically. If an action refers to an addon that is no longer installed, disabled, not loaded, or a profile that no longer exists, the rule is flagged in red in the settings page and in the change dialog, and that action is skipped.

## Installing by hand

Copy this folder into `World of Warcraft\_retail_\Interface\AddOns\AutoSettingsManager` (and/or `_forever_`).

## Development and releases

Work happens on the `dev` branch. Merging into `main` runs the **Draft release** workflow, which drafts a GitHub release tagged with the `## Version:` from `AutoSettingsManager.toc` (for example `v0.1.0`) and fills it with GitHub's generated changelog. Bump `## Version:` in both TOC files before merging; if the release for that version is already published, the workflow leaves it alone and warns instead. Drafts are published by hand from the Releases page.

## License

Released under the [MIT License](LICENSE).
