# Build 45: Aurora device regression

- Baseline: validation/next-1.2.0 at 5b4e307. iPhone About verified 1.2.0 (44); Aurora was selected but Settings and Home rendered black behind their cards.
- Fix: own each root navigation screen's themed background at the scroll surface, paint a static color wash independent of the animation timeline, and draw a noninteractive four-sided frame. Theme preferences, tracked records, sources, and the public landing page are unchanged. Web About version metadata stays in sync with the experimental iOS build.
- Checks: run node --test tests/web.test.mjs, then the iOS validation workflow. The new UI check selects Aurora through the actual Settings picker, checks screenshot gutter pixels instead of labels, and verifies Home and the selection after relaunch. It observes the Aurora-only Color control instead of relying on the theme menu accessibility value, which was empty in run #114.
- Device acceptance: back up, sign the Build 45 IPA with the existing installation identity, and install over Build 44. Confirm About shows 1.2.0 (45). Verify a visible colored wash and full frame on Settings and Home with Aurora/Aurora, then close and reopen. Existing settings, folders, and tracked apps should remain. Simulator results are not device sign-off.
- No merge, tag, or public release before the owner verifies on iPhone.
