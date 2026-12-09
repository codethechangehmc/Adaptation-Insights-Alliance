# Rules for place names on the intervention sheet (int-s2-v2.20, 24 Nov 2026).
# From the study of how the 13 test documents state their places (12 projects), against the gold standards of 19 Nov:
#  - a list written as one name ("named localities including Taghbalet, Tazarine, Ait Boudaoud, Ferkla Soufla",
#    Morocco) is the places it lists;
#  - the country under another form ("Kingdom of Morocco", "DJIBOUTI") is the country;
#  - the whole country in words ("all 10 districts of Lesotho", "national reach via DAT partnerships", Kenya) is the
#    country;
#  - places named only as the subject of a master plan, a feasibility study, a funding proposal or a flagship programme
#    are not places of implementation (Rwanda: the five lakes of the water use master plan, the Volcanoes Region
#    districts of a flood proposal);
#  - a level word ("Zoba", "Sub-Zoba"), a phrase ("Initially 8 counties, expanded to 16 counties", "AMTA hubs") and an
#    organisation ("Lesotho Meteorological Services", "Ministry of Environment and Forestry") are not places;
#  - a place's type is read from its own name when the document gives no level ("Intermediate Gheris basin",
#    "CT Ferkla Soufla", "Lunga Local Forest").
# Pure functions, no document text: tested in t_places_20261124.R.

`%||%` <- function(x, y) if (is.null(x)) y else x
.pl_iso <- function(x) suppressWarnings(countrycode::countrycode(x, "country.name", "iso3c", warn = FALSE))

# "named localities including A, B, C and D" -> c("A", "B", "C", "D"); a name without a list word is returned as is
place_split_list <- function(nm) {
  m <- regexpr("\\b(including|such as|namely|notably|in particular)\\b|:", nm, perl = TRUE, ignore.case = TRUE)
  if (m < 0) return(nm)
  rest <- substr(nm, m + attr(m, "match.length"), nchar(nm))
  parts <- trimws(strsplit(rest, "\\s*(,|;|/|\\band\\b)\\s*", perl = TRUE)[[1]])
  parts <- parts[nzchar(parts) & grepl("^[A-Z]", parts)]
  if (length(parts)) parts else nm
}

# "Kingdom of Morocco" with country "Morocco": TRUE. "Lesotho Meteorological Services": FALSE.
place_country_form <- function(nm, ctry) {
  if (!nzchar(ctry %||% "") || !nzchar(nm %||% "")) return(FALSE)
  core <- trimws(gsub("^(the\\s+)?((federal|democratic|islamic|united|people'?s)\\s+)*(kingdom|republic|state|union)\\s+of\\s+(the\\s+)?", "",
                      trimws(nm), ignore.case = TRUE, perl = TRUE))
  ic <- .pl_iso(ctry); ia <- .pl_iso(core)
  !is.na(ic) && !is.na(ia) && ic == ia && nchar(core) <= nchar(ctry) + 4
}

# the whole country in words
place_whole_country <- function(nm) grepl(paste0("\\b(nation(al|wide)|countrywide|country-wide|whole country|entire country)\\b|",
  "\\b(all|every)\\b[^;]{0,25}\\b(districts?|regions?|provinces?|counties|zobas?|woredas?|governorates?|prefectures?|islands?)\\b"),
  nm, ignore.case = TRUE, perl = TRUE)

# an intervention whose only work is a plan, a study or a proposal about places
place_plan_only <- function(statement) {
  s <- tolower(statement %||% "")
  grepl("\\b(master ?plans?|feasibility stud(y|ies)|proposals?|flagship)\\b", s, perl = TRUE) &&
    !grepl("\\b(construct|built|build|rehabilit|install|distribut|plant|train|pilot|equip|restor|irrigat|nurser|demonstrat|implement)", s, perl = TRUE)
}

# why a name is not a place, or "" (the checks that need no document text)
place_name_problem <- function(nm) {
  n <- trimws(gsub("\\s+", " ", nm %||% ""))
  if (!nzchar(n)) return("")
  l <- tolower(n)
  if (grepl("^(the\\s+)?(sub[- ]?)?(zobas?|woredas?|kebeles?|districts?|regions?|provinces?|count(y|ies)|communes?|villages?|sites?|areas?|zones?|wards?|chiefdoms?|municipalit(y|ies)|governorates?|prefectures?|cercles?|wilayas?|localit(y|ies)|communit(y|ies)|islands?|sectors?|cells?)(\\s+level)?$", l, perl = TRUE))
    return("an administrative level, not a place")
  if (grepl("\\d+\\s+[a-z]", n, perl = TRUE) || grepl("\\b(initially|expanded|including|via|reach(ed)?|across|through|various|several|selected|remaining|additional)\\b", l, perl = TRUE))
    return("a description, not the name of a place")
  w <- strsplit(n, " ")[[1]]
  if (length(w) >= 2 && grepl("^[a-z]{3,}s$", w[length(w)])) return("a description, not the name of a place")
  if (grepl("\\b(ministry|minist[e\u00e8]re|department|directorate|services?|agency|authority|commission|secretariat|bureau|unit|committee|programme|program|fund|organi[sz]ation)\\b", l, perl = TRUE))
    return("an organisation")
  ""
}

# the type of a place read from its own name, or ""
place_type_in_name <- function(nm, loc_type) {
  l <- tolower(nm %||% "")
  if (grepl("^c\\.?\\s?t\\.?\\b", l, perl = TRUE)) return("commune/sub-county")
  kw <- regmatches(l, regexpr("\\b(basin|watershed|catchment|forest|park|reserve|district|region|province|county|commune|municipal|ksar|ksour|douar|village|perimeter|scheme|school|centre|center|institute|nursery|site|farm|lake|river|oasis|island|valley|road|track)\\b", l, perl = TRUE))
  if (!length(kw)) return("")
  if (kw %in% c("institute", "nursery")) return("site (farm, school, facility)")
  if (kw %in% c("road", "track")) return("other")
  if (kw %in% c("ksour", "douar")) return("village")
  loc_type(kw)
}
