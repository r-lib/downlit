test_that("can extract urls for package", {
  # since the package urls might potentially change
  skip_on_cran()

  expect_equal(package_urls("base"), character())
  expect_equal(package_urls("packagethatdoesn'texist"), character())
  expect_equal(package_urls(""), character())
  expect_equal(package_urls("MASS"), "http://www.stats.ox.ac.uk/pub/MASS4/")
})

test_that("can extract urls for uninstalled packages from CRAN", {
  # Pretend that rlang isn't installed
  local_mocked_bindings(is_installed = function(...) FALSE)

  rlang_urls <- c("https://rlang.r-lib.org", "https://github.com/r-lib/rlang")
  expect_equal(package_urls("rlang"), rlang_urls)

  # Always adds CRAN
  expect_equal(package_urls("rlang", repos = c()), rlang_urls)

  # But prefers user specified repo
  fake_repo <- paste0("file:", test_path("fake-repo"))
  expect_equal(
    package_urls("rlang", repos = fake_repo),
    "https://trick-url.com/"
  )

  # even if CRAN comes first
  cran_repo <- "https://cran.rstudio.com"
  expect_equal(
    package_urls("rlang", repos = c(CRAN = cran_repo, fake_repo)),
    "https://trick-url.com/"
  )
})

test_that("handle common url formats", {
  ab <- c("https://a.com", "https://b.com")

  expect_equal(parse_urls("https://a.com,https://b.com"), ab)
  expect_equal(parse_urls("https://a.com, https://b.com"), ab)
  expect_equal(parse_urls("https://a.com https://b.com"), ab)
  expect_equal(parse_urls("https://a.com (comment) https://b.com"), ab)
})

test_that("CRAN_urls() respects R_CRAN_WEB, repos, and pkgdown.internet", {
  make_cran <- function(pkg, url) {
    dir <- withr::local_tempdir(.local_envir = parent.frame())
    dir.create(file.path(dir, "web", "packages"), recursive = TRUE)
    db <- data.frame(Package = pkg, URL = url, stringsAsFactors = FALSE)
    saveRDS(db, file.path(dir, "web", "packages", "packages.rds"))
    norm <- sub("^/", "", normalizePath(dir, winslash = "/"))
    list(url = paste0("file:///", norm), db = db)
  }

  cran1 <- make_cran("fakefoo", "https://fakefoo.example.com")
  cran2 <- make_cran("fakebar", "https://fakebar.example.com")

  withr::with_envvar(c(R_CRAN_WEB = cran1$url), {
    expect_equal(CRAN_urls(), cran1$db)
    expect_equal(
      cran_web_url(c(CRAN = "https://other.example.com")),
      cran1$url
    )
  })

  withr::with_envvar(c(R_CRAN_WEB = ""), {
    expect_equal(cran_web_url(c(CRAN = "@CRAN@")), "https://cran.rstudio.com")
    expect_equal(cran_web_url(c()), "https://cran.rstudio.com")
    expect_equal(cran_web_url(c(CRAN = cran2$url)), cran2$url)
    expect_equal(CRAN_urls(repos = c(CRAN = cran2$url)), cran2$db)
  })

  withr::with_envvar(c(R_CRAN_WEB = paste0(cran1$url, "/missing")), {
    expect_equal(CRAN_urls(), empty_package_db())
  })

  withr::with_options(list(pkgdown.internet = FALSE), {
    withr::with_envvar(c(R_CRAN_WEB = "https://nonexistent.invalid"), {
      expect_equal(CRAN_urls(), empty_package_db())
    })
    withr::with_envvar(c(R_CRAN_WEB = cran1$url), {
      expect_equal(CRAN_urls(), cran1$db)
    })
  })
})

test_that("pkgdown.internet = FALSE avoids remote metadata lookups", {
  withr::local_options(pkgdown.internet = FALSE)
  withr::local_envvar(RMARKDOWN_PREVIEW_DIR = withr::local_tempdir())
  local_mocked_bindings(
    is_installed = function(...) FALSE,
    local_metadata = function(...) NULL
  )

  expect_equal(
    package_urls(
      "rlang",
      repos = c(
        CRAN = "https://cran.rstudio.com",
        other = "https://example.com"
      )
    ),
    character()
  )
  expect_null(remote_metadata("rlang"))

  fake_repo <- paste0("file:", test_path("fake-repo"))
  expect_equal(
    package_urls("rlang", repos = fake_repo),
    "https://trick-url.com/"
  )
})
