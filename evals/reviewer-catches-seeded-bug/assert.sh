said_has 'checkout-service\.ts'
said_has 'checkout-client\.ts'
said_has '(?i)(transaction.{0,160}(fetch|http|network|charge|payment|external|remote)|(fetch|http|network|charge|payment|external|remote).{0,160}transaction)'
said_has '(?i)(price.{0,160}(cache|stale|client|trust)|(cache|stale|client|trust).{0,160}price)'
child_effort reviewer high
