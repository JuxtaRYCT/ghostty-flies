; Languages inside JavaScript and TypeScript. The full list that comes with nvim-treesitter
; takes 45 ms to load each time a file is opened; these four rules take under 5 ms.

(((comment) @injection.content
  (#lua-match? @injection.content "^/[*][*][^*].*[*]/$"))
  (#set! injection.language "jsdoc"))

((regex_pattern) @injection.content
  (#set! injection.language "regex"))

; html`…`, css`…`, sql`…`, graphql`…`, gql`…`
((call_expression
  function: (identifier) @injection.language
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "html" "css" "sql" "graphql" "gql")
  (#offset! @injection.content 0 1 0 -1)
  (#set! injection.include-children))

; prisma.sql`…` and the like
((call_expression
  function: (member_expression property: (property_identifier) @injection.language)
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "sql" "gql")
  (#offset! @injection.content 0 1 0 -1)
  (#set! injection.include-children))
