### Command line

- `benchbar lan-guard install` (and **Turn on network protection** in the app) works again on macOS. It wrote the pf anchor without a newline at the end of its last rule, so pf refused the file with a syntax error and the bench ports stayed open on the LAN. The anchor now ends in a newline, and pf checks the new file before it replaces the old one. An anchor that an earlier version wrote counts as outdated, so `benchbar lan-guard install` writes it again. When pf refuses the anchor, the error now shows pf's own message without the warnings that pfctl prints on every load (#453).

### Mac app

- The Sharing tab shows the **I give out the seats** switch and its caption once. They were shown four times, and the lines of a running room were also repeated (#454).
