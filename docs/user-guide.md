# Your ecomod RStudio environment

## Access

Open `https://<your-server>/` in your browser and log in with username `rstudio` and the password you got from me. There is no other access to the machine (no SSH). Anything that has to be done on the machine itself, I do for you.

## Where things are

The server has two kinds of places: your **home folder**, where your own files live, and **`/opt`**, where the preinstalled software lives. RStudio's *Files* pane opens in your home folder, so NetLogo, InVEST and NetVest don't show up there. That is expected: they are installed once for everyone, outside your home.

```
/
├── home/rstudio/              ← your home folder (~), where the Files pane opens
│   ├── RStudio-Server/        ← synced with your Nextcloud (if set up)
│   ├── R/                     ← R packages you installed yourself
│   ├── NetVest/               ← your own NetVest copy (after the setup step below)
│   └── …                      ← your projects and data
└── opt/                       ← preinstalled software, read-only
    ├── netlogo/
    │   ├── 6.2.1/
    │   ├── 6.4.0/
    │   └── 7.0.4/
    ├── NetVest/               ← original, copy it before use
    └── conda/envs/invest/     ← InVEST 3.11.0 (Python 3.9)
```

You never need to open `/opt` to use the software: you just put its path into your R code, as in the examples below. To look at it anyway, click the `…` button at the right end of the path bar in the *Files* pane and enter `/opt`.

## ⚠️ There is no backup

Nothing is backed up. If the server fails or is deleted, all your files are lost. Protect your work like this:

- **Nextcloud sync (optional):** the folder `~/RStudio-Server` can sync both ways with a folder of the same name in your Nextcloud, every 15 minutes. I set this up for you. Follow [Syncing your RStudio Server with Nextcloud](nextcloud-sync.md), which explains how to create the folder and an app password and send them to me. This is a sync, not a backup: a file you delete on one side is deleted on the other side too. **Use this for data exchange**, do not put your git repositories here. 
- **Git:** push your code to GitHub/GitLab regularly.

Everything outside `~/RStudio-Server` stays only on the server.

## What survives an update

I update the software from time to time. Your whole home folder survives updates, including the R packages you installed yourself. Everything in `/opt` is replaced by the new version. If you need software that you can't install as an R package yourself (for example a system library), ask me and I'll add it for everyone.

## Long-running jobs

RStudio sessions don't time out. A job keeps running after you close the browser tab, but you can't log in again until it has finished. To avoid this, start long jobs as [background jobs](https://docs.posit.co/ide/user/ide/guide/tools/jobs.html) (*Background Jobs* tab next to the *Console*).

## Preinstalled software

- **R 4.6.2** with the rocker/geospatial stack (tidyverse, sf, terra, raster, stars, GDAL/PROJ, …)
- **Extra R packages:** bench, betapart, clustermq, devtools, furrr, future, future.apply, future.batchtools, igraph, landscapemetrics, magick, microbenchmark, nlrx, plotrix, rasterVis, rcdd, Rcpp, remotes, RInside, rjags (with JAGS), rslurm, skimr, ssh, targets, usethis, vegan, withr
- **From GitHub:** Refforts (dev2.0), NLMR, landscapetools
- **Java 21**
- **NetLogo** 6.2.1, 6.4.0 and 7.0.4, see below
- **InVEST 3.11.0**, see below

## InVEST

InVEST runs in its own Python 3.9 at `/opt/conda/envs/invest/bin/python`. To use it from R:

```r
reticulate::use_python("/opt/conda/envs/invest/bin/python")
```

To check the installed version from R:

```r
reticulate::import("natcap.invest")$`__version__`
```

## NetLogo

Three versions are installed under `/opt/netlogo/`: `6.2.1`, `6.4.0` and `7.0.4`. They run headless only; there is no NetLogo GUI. Use them from R via nlrx. The preinstalled nlrx 0.5 works with NetLogo 7 models (`.nlogox`):

```r
library(nlrx)
nl <- nl(nlversion = "7.0.4",
         nlpath    = "/opt/netlogo/7.0.4",
         modelpath = "~/my-model/model.nlogox",
         jvmmem    = 4096)
```

### NetLogo 6 models

nlrx 0.5 refuses NetLogo 6 models (`.nlogo`) and suggests upgrading NetLogo or downgrading nlrx. To keep running a NetLogo 6 model, install nlrx 0.4.6 once into your own R library:

```r
remotes::install_version("nlrx", version = "0.4.6")
```

Then use `nlversion = "6.2.1"` or `"6.4.0"` with the matching `nlpath`. Your copy lives in `~/R` and survives server updates; it takes precedence over the preinstalled nlrx until you remove it with `remove.packages("nlrx")`.

## NetVest (EFForTS-ABM + InVEST Habitat Quality)

NetVest is installed read-only at `/opt/NetVest`. It writes its outputs into its own folder, so you first need your own copy in your home folder. Run this once in the RStudio *Terminal* tab:

```sh
mkdir -p ~/NetVest && cp -rL /opt/NetVest/. ~/NetVest/
```

Then use NetLogo **6.2.1**, the version NetVest needs, with the model `~/NetVest/EFForTS-ABM.nlogo`:

```r
nl <- nl(nlversion = "6.2.1",
         nlpath    = "/opt/netlogo/6.2.1",
         modelpath = "~/NetVest/EFForTS-ABM.nlogo",
         jvmmem    = 4096)
```

Outputs end up in `~/NetVest/output` and `~/NetVest/ncinv/habitatquality/output`.

## VS Code (optional)

If you prefer VS Code for editing, git or Python work, it runs at `https://<your-server>/code/` with the same password. It shows the same files as your RStudio home folder, but under a different path: `/config/workspace` instead of `/home/rstudio`, and `~` in the VS Code terminal is not your home folder. VS Code has Python 3, Node.js, gcc/make and Playwright, but no R, NetLogo or InVEST, so run those from RStudio.

## Questions

Questions or missing packages → just message me.
