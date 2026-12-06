# LarpScanMax Roadmap

This is the plan for where LarpScanMax is heading. It is a guide, not a promise: if testing
shows something needs attention sooner, it moves up. Every change that ships is listed in the
[changelog](CHANGELOG.md).

**Current version: 0.1.2**

## How versions work

LarpScanMax follows [Semantic Versioning](https://semver.org/) and stays below 1.0 until it is
ready for an official release.

- **Minor version (0.2.0, 0.3.0, ...)** is a planned release with a theme, listed below.
- **Patch version (0.2.1, 0.2.2, ...)** is a bug fix between planned releases.
- **1.0.0** is the official release.

## Plan

| Version | Theme | What goes in it |
|---|---|---|
| 0.1.x | First builds | Core app, PC scan, home network scan and early fixes (current) |
| 0.2 | Quality of life | Big usability improvements, quieter and more useful warnings, small fixes |
| 0.3 | Major visual update | A redesigned look, layout and animations |
| 0.4 | More tools and scans | New checks and new scan types |
| 0.5 | Optimization | Faster scans and lower resource use |
| 0.6 | Custom requests | Features requested by users and friends |
| 0.7 to 0.9 | Open slots | Changes that testing shows are needed |
| 1.0 | Official release | Tested on several real PCs and networks, polished, and tagged as the first stable version |

## Planned for 0.2 (quality of life)

- New devices that use randomized addresses (phones, tablets, laptops) are shown as a note
  instead of a warning, since those addresses change often.
- The router's plain-HTTP admin page and the MQTT port are shown as notes when the router also
  offers HTTPS, with an explanation of what they mean.
- Other small usability fixes found while testing.

## Ideas for later

These are not scheduled yet. They are here so they are not forgotten.

- More maker labels for devices found on the network.
- Extra scan types and checks (0.4).
- Speed and resource tuning for long scans (0.5).

## Suggest something

Found a problem or have an idea? Open an issue in this repository.
