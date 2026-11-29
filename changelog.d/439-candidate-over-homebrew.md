### Install

- On a Mac where Homebrew installed the BenchBar app, the install line of a release candidate (`install.sh --version vX.Y.Z-rc.N`) stops with exit 1, changes nothing and says how to try the candidate (remove Homebrew's copies first, the cask before the formula; your benches and settings stay) and how to go back, then `benchbar repair`. It said "nothing for this installer to do" and exited 0 (#439).
