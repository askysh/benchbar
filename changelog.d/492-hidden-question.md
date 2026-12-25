### Command line

- `benchbar repair` and `benchbar adopt` show their "Apply N change(s)?" question again. Since 0.9.0 it was asked but not shown, so the terminal seemed to wait for nothing and the next key cancelled the run. Error messages of the same run could be missing too (#492).
- After `benchbar repair` restarted a bench, it waits until the bench answers before it checks the site. A good repair no longer ends with "Site ping: ping returned 000" (#492).
- `benchbar doctor` no longer says that a healthy runner "hangs" when the check itself takes longer than a few seconds (#492).
- A `benchbar adopt` that you answer with no ends with "Cancelled", without a "Command failed" line (#492).

### Install

- On Linux, the install plan says "this computer has 8 GB of RAM", not "this Mac" (#492).
