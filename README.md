# Publication dashboard

A dashboard of my peer-reviewed publications, built with R and Quarto,
fed from OpenAlex via my ORCID iD, and rebuilt weekly by GitHub Actions.

## How it works

```
ORCID iD ──► OpenAlex API ──► R/fetch_publications.R ──► data/publications.csv
                                     ▲                          │
                         data/themes.csv (your themes)          ▼
                         data/overrides.csv (fixes)     index.qmd ──► GitHub Pages
```

* **OpenAlex** finds every work linked to your ORCID iD and adds citation
  counts, journal, open-access status, research topics and keywords.
* **data/themes.csv** holds *your own* themes. Each row is a theme name and a
  regular expression matched against the title, keywords and topics.
  A paper can belong to several themes. Unmatched papers show as "Unassigned".
* **data/overrides.csv** fixes individual papers by DOI. Set `themes` to a
  `;`-separated list to force themes, or to `exclude` to hide a paper.

## One-time setup

1. **Check your ORCID record** at orcid.org: make sure your works are listed
   and visible to "Everyone". Link Crossref (Add works → Search & link →
   Crossref Metadata Search) so new DOIs are added automatically.
2. **Get a free OpenAlex API key** at https://openalex.org/settings/api
   (optional for a small record, but recommended).
3. Put your ORCID iD in `config.yml`.
4. Locally, add the key to a file named `.Renviron` in this folder
   (it is git-ignored):
   ```
   OPENALEX_API_KEY=your-key-here
   ```
5. Run once in R from this folder:
   ```r
   install.packages(c("httr2","dplyr","tidyr","purrr","stringr","readr","yaml",
                      "ggplot2","plotly","DT","forcats","scales","rmarkdown","knitr"))
   source("R/fetch_publications.R")
   ```
   Open `data/publications.csv`, look at the `keywords` and `topics` columns,
   then edit `data/themes.csv` until the themes look right. Re-run, then
   render with `quarto render index.qmd` (or the Render button in RStudio).
6. **Create a GitHub repository** and push this folder.
7. In the repository on GitHub:
   * Settings → Secrets and variables → Actions → New repository secret:
     `OPENALEX_API_KEY`.
   * Settings → Pages → Source: **GitHub Actions**.
   * Actions tab → "Update publications dashboard" → **Run workflow**.

The dashboard appears at `https://<your-username>.github.io/<repo-name>/`.

## Keeping it updated

* The workflow runs every Monday, and whenever you push changes to the themes,
  overrides, config or dashboard. You can also run it by hand from the Actions tab.
* Each run commits the refreshed `data/publications.csv`, so the git history
  shows when papers and citations were added.
* New papers reach the dashboard once they are on your ORCID record and
  OpenAlex has indexed them, usually within a few weeks of publication.
  With Crossref auto-update on ORCID, you don't need to do anything.

## Notes

* Citation counts and h-index are OpenAlex's and differ from Google Scholar,
  Scopus and Web of Science.
* "Peer-reviewed" here means OpenAlex types `article` and `review`. Change
  `work_types` in `config.yml` to include book chapters or preprints.
* GitHub Actions turns scheduled workflows off after 60 days without commits.
  The weekly data commit usually prevents that; if it happens, re-enable it on
  the Actions tab.
