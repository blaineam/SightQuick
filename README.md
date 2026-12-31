<p align="center">
  <a href="https://wemiller.com/apps/sightquick/"><img src="docs/readme/icon.png" width="128" height="128" alt="SightQuick's app icon"></a>
</p>

<h1 align="center">SightQuick</h1>

<p align="center"><b>Zero in minutes.</b></p>

<p align="center">
  <a href="https://apps.apple.com/app/id6776991403"><img src="docs/readme/app-store.png" height="44" alt="Get SightQuick on the App Store"></a>&nbsp;
  <a href="https://wemiller.com/apps/sightquick/"><img src="docs/readme/website.png" height="44" alt="See more on the website"></a>
</p>

<p align="center">
  <img src="docs/readme/hero.webp" width="100%" alt="Three SightQuick screens on an iPhone: recent targets, a new target ready to print, and a result that says four clicks left and three clicks down">
</p>

Zeroing a scope can take a whole box of ammo, a lot of squinting, and some arithmetic you'd rather not do at a bench. SightQuick does the arithmetic. Print a target, fire a group, take a photo, and it tells you how many clicks to turn each dial.

It works for rifles, pistols with a red dot, and bows. The measuring happens on your iPhone, and your photos never leave it.

## How a session goes

- **Print a target.** Any printer and plain paper will do. The code in the corner tells the app the exact size of the page.
- **Shoot a group.** Three or more shots at the orange dot, from a steady rest.
- **Take a photo.** An angled one is fine. SightQuick straightens the page and finds the holes, and you can nudge any it got wrong.
- **Dial the clicks.** You get something like "left 4, down 3", in MOA or MIL. With a bow, it tells you which way to move the sight, and how far.
- **Check your work.** Shoot a second group, and SightQuick learns how far your scope really moves with each click.
- **Keep the numbers.** Save a profile for every setup, and look back at the size of each group. Numbered ladder sheets let you compare several groups in one photo.

As always, the safety rules of your range come first.

## What's free

The app is free, and so is your first target. After that, each new target uses a print credit, and a ladder sheet uses two. Scanning is always free, so you can photograph the same target again as you dial in. There's no subscription, and credits don't expire. [Prices are here](https://wemiller.com/apps/sightquick/pricing/).

## Get it

[Download SightQuick from the App Store](https://apps.apple.com/app/id6776991403). It's an iPhone app, and it needs iOS 26 or later.

## Build it yourself

You need a Mac with a current version of Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen), which writes the project file for you.

```sh
brew install xcodegen
git clone https://github.com/blaineam/sightquick.git
cd sightquick
xcodegen generate
open SightQuick.xcodeproj
```

Choose the SightQuick scheme and press Run. Print credits work in the Simulator with pretend money.

How does a phone measure a hole in a piece of paper? [How SightQuick works](docs/HOW-IT-WORKS.md) explains the printed marks, the math and the tests.

## Lend a steady hand

Bugs, ideas and pull requests are all welcome. [Open an issue](https://github.com/blaineam/sightquick/issues), or read [how to contribute](CONTRIBUTING.md) first. We keep things friendly here, and the [code of conduct](CODE_OF_CONDUCT.md) says how. For a security problem, please use **Report a vulnerability** on the Security tab.

## License

SightQuick's code is free software under the [GNU AGPL, version 3 or later](LICENSE). Read it, learn from it, change it and share it, as long as you pass the same freedoms on.

The name, icon and artwork stay with SightQuick, and [TRADEMARKS.md](TRADEMARKS.md) explains what that means for a fork. Parts made by other people keep [their own licenses](THIRD-PARTY-NOTICES.md).

<p align="center"><sub>Made by <a href="https://wemiller.com">Blaine Miller</a>, along with <a href="https://wemiller.com/apps/">a whole family of apps</a>.</sub></p>
