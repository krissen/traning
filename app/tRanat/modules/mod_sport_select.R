# mod_sport_select.R — global sport bucket selector.
#
# The choices come from .sport_choices() in R/sport_filter.R, which the
# dashboard uses too.

sport_select_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::selectInput(
    ns("sport"),
    label = "Sport", # visible label needed for screen readers
    choices = traning:::.sport_choices(),
    selected = "running",
    width = "100%"
  )
}

sport_select_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) {
    shiny::reactive({
      val <- input$sport
      # nzchar(NA) returns NA, which makes `if (...)` raise; guard
      # explicitly. Also coerce non-character values defensively so a
      # stray numeric/logical input can't reach downstream sport= args.
      if (is.null(val) || !is.character(val) || is.na(val) ||
        !nzchar(val)) {
        "running"
      } else {
        val
      }
    })
  })
}
