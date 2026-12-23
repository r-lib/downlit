remote_urls <- function(package) {
  local <- getOption("downlit.local_packages")
  if (has_name(local, package)) {
    base_url <- local[[package]]
    list(
      reference = file.path(base_url, "reference"),
      article = file.path(base_url, "articles")
    )
  } else {
    remote_metadata(package)$urls
  }
}

remote_package_reference_url <- function(package) {
  remote_urls(package)$reference
}
remote_package_article_url <- function(package) {
  remote_urls(package)$article
}

# Retrieve remote metadata ------------------------------------------------

remote_metadata <- function(package) {
  # Is the metadata installed with the package?
  meta <- local_metadata(package)
  if (!is.null(meta)) {
    return(meta)
  }

  # Otherwise, look in package websites, caching since this is a slow operation
  tempdir <- Sys.getenv("RMARKDOWN_PREVIEW_DIR", unset = tempdir())
  dir.create(file.path(tempdir, "downlit"), showWarnings = FALSE)
  cache_path <- file.path(tempdir, "downlit", package)

  if (file.exists(cache_path)) {
    readRDS(cache_path)
  } else if (has_internet()) {
    meta <- remote_metadata_slow(package)
    saveRDS(meta, cache_path)
    meta
  } else {
    NULL
  }
}

local_metadata <- function(package) {
  local_path <- system.file("pkgdown.yml", package = package)
  if (local_path == "") {
    NULL
  } else {
    yaml::read_yaml(local_path)
  }
}

remote_metadata_slow <- function(package) {
  if (!has_internet()) {
    return(NULL)
  }

  urls <- package_urls(package)

  for (url in urls) {
    url <- paste0(url, "/pkgdown.yml")
    yaml <- tryCatch(fetch_yaml(url), error = function(e) NULL)
    if (is.list(yaml)) {
      if (has_name(yaml, "articles")) {
        yaml$articles <- unlist(yaml$articles)
      }
      if (!has_name(yaml, "urls")) {
        base_url <- dirname(url)
        yaml$urls <- list(
          reference = paste0(base_url, "/reference"),
          article = paste0(base_url, "/articles")
        )
      }
      return(yaml)
    }
  }

  NULL
}

fetch_yaml <- function(url) {
  path <- tempfile()
  if (suppressWarnings(utils::download.file(url, path, quiet = TRUE) != 0)) {
    abort("Failed to download")
  }

  # This call may warn if the URL doesn't have a final LF;
  # see pkgdown issue #1419
  suppressWarnings(yaml::read_yaml(path))
}

# Helpers -----------------------------------------------------------------

package_urls <- function(package, repos = getOption("repos")) {
  if (package == "") {
    # if e.g. library(a$pkg) then pkg is ""
    return(character())
  }

  if (is_installed(package)) {
    path <- system.file("DESCRIPTION", package = package)
    # If the package is installed, use its DESCRIPTION
    url <- read.dcf(path, fields = "URL")[[1]]
  } else {
    # Otherwise try repo metadata, always trying CRAN last
    user_repos <- repos[names2(repos) != "CRAN"]
    if (!has_internet()) {
      user_repos <- user_repos[is_local_repo(user_repos)]
    }
    meta <- c(lapply(user_repos, repo_urls), list(CRAN_urls(repos = repos)))
    urls <- unlist(lapply(meta, function(pkgs) {
      pkgs$URL[match(package, pkgs[["Package"]])]
    }))

    # Take first non-NA (if any)
    url <- urls[!is.na(urls)]
    if (all(is.na(urls))) {
      url <- NA_character_
    } else {
      url <- urls[!is.na(urls)][[1]]
    }
  }

  parse_urls(url)
}

parse_urls <- function(x) {
  urls <- trimws(strsplit(trimws(x), "[,\\s]+", perl = TRUE)[[1]])
  urls <- urls[grepl("^http", urls)]

  sub_special_cases(urls)
}

has_internet <- function() {
  !isFALSE(getOption("pkgdown.internet"))
}

is_local_repo <- function(repos) {
  grepl("^file:", repos)
}

# repo_urls and CRAN_urls_cached memoised in .onLoad
repo_urls <- function(repo) {
  # Only works if the repo exposes the URL field in PACKAGES, and most don't
  as.data.frame(
    utils::available.packages(repos = repo, fields = "URL"),
    stringsAsFactors = FALSE
  )
}

CRAN_urls <- function(repos = getOption("repos")) {
  url <- cran_web_url(repos)
  if (!has_internet() && !is_local_repo(url)) {
    return(empty_package_db())
  }

  CRAN_urls_cached(url)
}

CRAN_urls_cached <- function(url) {
  withr::local_envvar(R_CRAN_WEB = url)
  # Cache failures as empty DB to avoid repeated network timeouts in a session
  tryCatch(
    suppressWarnings(tools::CRAN_package_db()),
    error = function(e) empty_package_db()
  )
}

cran_web_url <- function(repos = getOption("repos")) {
  cran_web <- Sys.getenv("R_CRAN_WEB")
  if (nzchar(cran_web)) {
    return(cran_web)
  }

  if (has_name(repos, "CRAN")) {
    cran_repo <- repos[["CRAN"]]
    if (is_string(cran_repo) && nzchar(cran_repo) && cran_repo != "@CRAN@") {
      return(cran_repo)
    }
  }

  # Substantially faster to use RStudio mirror: in my testing this reduced
  # download time from ~2s to 0.6s
  "https://cran.rstudio.com"
}

empty_package_db <- function() {
  data.frame(
    Package = character(),
    URL = character(),
    stringsAsFactors = FALSE
  )
}

# All rOpenSci repositories have a known pkgdown URL.
# Todo: could generalise this concept for other orgs.
sub_special_cases <- function(urls) {
  sub(
    "^https?://github.com/ropensci/(\\w+).*$",
    "https://docs.ropensci.org/\\1",
    urls
  )
}
