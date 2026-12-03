### Command line

- A `--background` run that is refused at once because more than one bench is possible now says so: exit 1 and the refusal, not an `op_id` line that says `starting` and exit 0. Its operation record ends `failed` (#413).
- `benchbar op wait` waits a moment for the `done` line of a run that has just finished, so the run's output file has it when `op wait` returns (#413).
- The `done` line of `benchbar pull` has `log`, the path of the run's log, as the one of `repair` has (#413).
