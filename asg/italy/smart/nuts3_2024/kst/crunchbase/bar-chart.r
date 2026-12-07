# ------------------------------------------------------------------------------
# bar-chart.r
# 1. Read every region HTML in the working folder (1 file = 1 region) and stack
#    their `var data=[...]` blocks into ONE data frame, keeping every field.
# 2. Add new columns to that data frame (RCA > 1, relatedness above median,
#    top-right quadrant).
# 3. Count regions per technology and save one bar-chart HTML per indicator.
#
# Parent and color of each technology come from the domain index (`parents`).
# Assumes `part1` and `part3` are loaded. Output = part1 + JSON data + part3.
# ------------------------------------------------------------------------------

setwd(paste0(dir, "/_code/viz/bar-chart/_source"))
part1 = paste(readLines("part-1.html"), collapse="\n") #before json data
part3 = paste(readLines("part-3.html"), collapse="\n") #after json data
library(jsonlite)

# LOAD PARENTS
if (d == "wipo") {setwd(paste0(root, "/1-data/DOMAIN/", d))
  parents <- unique(fread("index.csv")[, c("domain", "parent", "color")])}
if (d != "wipo") {setwd(paste0(dir, "/0-custom/domain/", d))
  parents <- unique(fread("index.csv")[, c("domain", "parent", "color")])}

# RStudio (script must be saved)
setwd(dirname(rstudioapi::getActiveDocumentContext()$path))

# ---- settings ----------------------------------------------------------------
n          <- 20        # how many technologies to show
side       <- "bottom"     # "top" = highest counts, "bottom" = lowest, "both"
rca_min    <- 1         # RCA threshold (strictly above)
folder     <- getwd()   # region files are read from here, charts are saved here
out_prefix <- "bar-"    # output files start with this; they are skipped on input

# ==============================================================================
# 1. READ ALL FILES -> ONE DATA FRAME
# ==============================================================================

read_region <- function(f) {
  txt <- paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  m   <- regmatches(txt, regexpr("(?s)var\\s+data\\s*=\\s*\\[.*?\\]\\s*;", txt, perl = TRUE))
  if (length(m) == 0) return(NULL)
  js  <- sub("(?s)^var\\s+data\\s*=\\s*", "", m, perl = TRUE)
  js  <- sub(";\\s*$", "", js)
  d   <- tryCatch(fromJSON(js), error = function(e) NULL)
  if (!is.data.frame(d) || nrow(d) == 0) return(NULL)
  cbind(region = tools::file_path_sans_ext(basename(f)), d, stringsAsFactors = FALSE)
}

files <- list.files(folder, pattern = "\\.html?$", full.names = TRUE, ignore.case = TRUE)
files <- files[!startsWith(basename(files), out_prefix)]   # never re-read our own charts

lst <- Filter(Negate(is.null), lapply(files, read_region))
if (length(lst) == 0) stop("No HTML file with a `var data=[...]` block found in ", folder)

# stack, keeping every field (a field missing in one file becomes NA there)
cols <- unique(unlist(lapply(lst, names)))
df   <- do.call(rbind, lapply(lst, function(d) { d[setdiff(cols, names(d))] <- NA; d[cols] }))
rownames(df) <- NULL

need <- c("id", "x", "y", "rca")
if (!all(need %in% names(df))) stop("Files must contain the fields: ", paste(need, collapse = ", "))
message(length(unique(df$region)), " regions, ", length(unique(df$id)), " technologies read")

# ==============================================================================
# 2. NEW COLUMNS
# ==============================================================================
med <- function(v) median(v, na.rm = TRUE)
df$x_median     <- ave(df$x, df$region, FUN = med)   # relatedness median within region
df$y_median     <- ave(df$y, df$region, FUN = med)   # complexity median within region
df$rca_above    <- df$rca > rca_min
df$rel_above    <- df$x > df$x_median
df$top_quadrant <- df$x > df$x_median & df$y > df$y_median

# ==============================================================================
# 3. COUNT REGIONS PER TECHNOLOGY + SAVE CHARTS
# ==============================================================================
flags  <- c("rca_above", "rel_above", "top_quadrant")
counts <- aggregate(df[flags], by = list(id = df$id), FUN = sum, na.rm = TRUE)

# parent + color: looked up in the domain index (`parents`: domain, parent, color)
# the technology `id` in the region files is matched to `domain` in the index
parents <- as.data.frame(parents, stringsAsFactors = FALSE)
parents <- parents[!duplicated(parents$domain), ]
i <- match(counts$id, parents$domain)
counts$parent <- as.character(parents$parent[i])
counts$color  <- as.character(parents$color[i])

if (anyNA(i)) warning(sum(is.na(i)), " technologies not found in index.csv: ",
                      paste(head(counts$id[is.na(i)], 10), collapse = ", "))
counts$parent[is.na(counts$parent)] <- "Other"
counts$color[is.na(counts$color)]   <- "#999999"

make_chart <- function(indicator, file, n = 12, side = "top") {
  d <- data.frame(id = counts$id, count = counts[[indicator]],
                  parent = counts$parent, color = counts$color, stringsAsFactors = FALSE)
  d <- d[order(-d$count, d$id), ]
  k <- min(n, nrow(d))
  d <- switch(side,
              top    = head(d, k),
              bottom = tail(d, k),
              both   = unique(rbind(head(d, k), tail(d, k))),
              stop("side must be 'top', 'bottom' or 'both'"))
  json <- toJSON(d, dataframe = "rows", pretty = TRUE, auto_unbox = TRUE)
  out  <- file.path(folder, file)
  writeLines(c(part1, json, part3), out, useBytes = TRUE)
  message("saved ", out, " (", nrow(d), " technologies)")
  invisible(d)
}

rca_chart  <- make_chart("rca_above",    paste0(out_prefix, "rca-", side, ".html"),         n, side)
rel_chart  <- make_chart("rel_above",    paste0(out_prefix, "relatedness-", side, ".html"), n, side)
quad_chart <- make_chart("top_quadrant", paste0(out_prefix, "quadrant-", side, ".html"),    n, side)
