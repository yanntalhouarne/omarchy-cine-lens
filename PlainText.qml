import QtQuick

// Safe Text wrapper forcing Text.PlainText so external movie titles and plots
// can never be interpreted as Qt rich text or HTML markup.
Text {
  textFormat: Text.PlainText
}
