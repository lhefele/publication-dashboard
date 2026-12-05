# Fetch your publications from OpenAlex using your ORCID iD,
# assign your own themes, and save a tidy CSV for the dashboard.
#
# Run from the project root:  Rscript R/fetch_publications.R
# The ORCID iD and contact email are read from config.yml.

suppressPackageStartupMessages({
  library(httr2)
  library(dplyr)
  library(purrr)
  library(stringr)
  library(readr)
  library(yaml)
})

`%||%` <- function(a, b) if (is.null(a)) b else a

cfg   <- yaml::read_yaml("config.yml")
orcid <- cfg$orcid
stopifnot("Set your ORCID iD in config.yml" = grepl("^[0-9]{4}-[0-9]{4}-[0-9]{4}-[0-9]{3}[0-9X]$", orcid))

# Work types counted as peer-reviewed. OpenAlex lists preprints, datasets,
# book chapters etc. under other types; add "book-chapter" here if you want them.
peer_reviewed_types <- cfg$work_types %||% c("article", "review")

# ---- 1. Download everything OpenAlex has for this ORCID -------------------
fetch_all <- function(orcid, types, mailto = NULL) {
  page    <- 1
  results <- list()
  repeat {
    req <- request("https://api.openalex.org/works") |>
      req_url_query(
        filter   = paste0("author.orcid:", orcid,
                          ",type:", paste(types, collapse = "|"),
                          ",is_paratext:false"),
        per_page = 200,
        page     = page
      ) |>
      req_user_agent("publication-dashboard (R; httr2)") |>
      req_retry(max_tries = 4) |>
      req_error(body = \(resp) tryCatch(substr(resp_body_string(resp), 1, 500),
                                        error = \(e) NULL))
    # Free API key from https://openalex.org/settings/api. Without one, requests
    # share a small daily budget with everyone on the same IP address
    # (GitHub Actions runners included), so set it locally in .Renviron and as
    # a repository secret on GitHub.
    api_key <- Sys.getenv("OPENALEX_API_KEY")
    if (nzchar(api_key)) req <- req_url_query(req, api_key = api_key)
    if (!is.null(mailto) && nzchar(mailto)) req <- req_url_query(req, mailto = mailto)

    body    <- req_perform(req) |> resp_body_json()
    results <- c(results, body$results)
    # Plain page= paging works without an API key (cursor paging does not).
    if (length(body$results) < 200 || page * 200 >= body$meta$count) break
    page <- page + 1
  }
  results
}

works <- fetch_all(orcid, peer_reviewed_types, cfg$contact_email)
message(length(works), " works found for ORCID ", orcid)

# ---- 2. Flatten into one row per publication -------------------------------
pluck_chr <- function(x, ...) as.character(purrr::pluck(x, ..., .default = NA))
collapse  <- function(lst, field) {
  v <- map_chr(lst %||% list(), \(e) e[[field]] %||% NA_character_)
  if (length(v) == 0) NA_character_ else paste(unique(na.omit(v)), collapse = "; ")
}

pubs <- map(works, \(w) tibble(
  openalex_id   = w$id,
  doi           = str_remove(w$doi %||% NA_character_, "^https://doi.org/"),
  title         = w$display_name %||% NA_character_,
  year          = as.integer(w$publication_year %||% NA),
  date          = pluck_chr(w, "publication_date"),
  type          = pluck_chr(w, "type"),
  journal       = pluck_chr(w, "primary_location", "source", "display_name"),
  citations     = as.integer(w$cited_by_count %||% 0L),
  open_access   = isTRUE(w$open_access$is_oa),
  oa_status     = pluck_chr(w, "open_access", "oa_status"),
  n_authors     = length(w$authorships),
  authors       = paste(map_chr(w$authorships, \(a) a$author$display_name %||% ""), collapse = ", "),
  field         = pluck_chr(w, "primary_topic", "field", "display_name"),
  subfield      = pluck_chr(w, "primary_topic", "subfield", "display_name"),
  primary_topic = pluck_chr(w, "primary_topic", "display_name"),
  topics        = collapse(w$topics, "display_name"),
  keywords      = collapse(w$keywords, "display_name")
)) |>
  list_rbind()

if (nrow(pubs) == 0) stop("No works found. Check that your ORCID record is public and lists your publications.")

# The same paper can appear twice (e.g. journal + repository copy): keep the most cited.
pubs <- pubs |>
  mutate(.key = coalesce(str_to_lower(doi), str_to_lower(title))) |>
  arrange(desc(citations)) |>
  distinct(.key, .keep_all = TRUE) |>
  select(-.key)

# ---- 3. Assign your own themes ---------------------------------------------
# data/themes.csv: one row per theme with a regex matched against
# title + keywords + topics. A paper can belong to several themes.
themes <- read_csv("data/themes.csv", show_col_types = FALSE)
haystack <- str_to_lower(paste(pubs$title, pubs$keywords, pubs$topics))
pubs$themes <- map_chr(seq_len(nrow(pubs)), \(i) {
  hit <- themes$theme[str_detect(haystack[i], regex(themes$pattern, ignore_case = TRUE))]
  if (length(hit) == 0) "Unassigned" else paste(hit, collapse = "; ")
})

# data/overrides.csv: hand-set themes or exclusions for specific DOIs.
overrides <- read_csv("data/overrides.csv", show_col_types = FALSE,
                      col_types = cols(.default = "c"))
if (nrow(overrides) > 0) {
  exclude <- overrides$doi[str_to_lower(overrides$themes) == "exclude"]
  set     <- filter(overrides, str_to_lower(themes) != "exclude")
  pubs <- pubs |>
    filter(!str_to_lower(doi) %in% str_to_lower(exclude)) |>
    rows_update(set, by = "doi", unmatched = "ignore")
}

# ---- 4. Save ----------------------------------------------------------------
pubs <- arrange(pubs, desc(date))
write_csv(pubs, "data/publications.csv", na = "")
writeLines(format(Sys.time(), "%Y-%m-%d %H:%M %Z"), "data/last_updated.txt")
message("Saved ", nrow(pubs), " publications to data/publications.csv")
