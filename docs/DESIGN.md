# Design direction

## Idea

A turn signal tells the people around you what's about to happen, with one shape and one color, and then it stops. The app should behave the same way: quiet until someone needs you, obvious when they do, gone once you've dealt with it.

## The mark

Three chevrons. They light in order, once, when an agent starts to need you, then stay lit until it's answered. In the menu bar it's a template image, so macOS tints it for light, dark and the wallpaper. A count sits beside it. With Reduce Motion on, it lights all at once.

| State | Icon |
| --- | --- |
| Nothing waiting | Three thin chevrons |
| Needs you | Three solid chevrons and a count |
| Paused | Chevrons with two bars |
| Problem | Chevrons with a dot |

Shape carries the state, and color only backs it up.

## Glass

The panel is a few separate cards of glass with nothing around them. Cards for agents that wait carry a little amber, the rest are clear. On macOS 26 and later it's Liquid Glass. Before that it's the system's blurred material in the same shapes, and with Reduce Transparency on it's solid.

Windows use the system's own sidebar and forms, which bring their own glass. The page behind a form is frosted, so a little of the desktop shows through. Glass cards are for what floats, so nothing inside a window gets it again.

## Color

| Use | Light | Dark |
| --- | --- | --- |
| Needs you (amber) | `#8A4500` text, `#FF9F0A` lamp | `#FFB340` |
| Finished (teal) | `#0B6F6A` | `#62D3CA` |
| Failed (red) | `#B62F27` | `#FF8B81` |
| Small explanations, running | black at 66% | white at 66% |

Everything else is the system's own: window materials, label colors and the accent color the person picked.

## Type and layout

The system font at the system's sizes. Times use monospaced digits so they don't jiggle. Standard controls, in a standard Settings window with a sidebar.

The panel under the menu bar puts who's waiting first, longest wait at the top. One row is one session: tool, folder, why, how long. Click it and that window comes forward.

## Sound

Two short sounds from the same family: rising for "needs you", falling for "finished". System sounds can be picked instead.

## Words

Short, plain, said the way a person would. "Codex needs you", not "Input required". Errors say what happened and what to do next.

## Access

- Every control works from the keyboard, and each row reads as one sentence in VoiceOver: "Codex, in checkout web, needs permission, waiting 4 minutes."
- No state is shown by color alone.
- Text is at least 4.5 to 1 against its background.
- Reduce Motion, Increase Contrast and larger text are respected.
