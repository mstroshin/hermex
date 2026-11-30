# Native messages in this fork

Ask your Hermes agent for a card with a photo, a comparison table or a form you can fill in. Each component appears inside the assistant's reply alongside its ordinary Markdown. Direct chats and group-room member replies use the same components. A form prepares a reply in the current chat or room thread's composer. You can edit the answers, add an attachment and press Send.

Hermex describes the format to a connected Hermes Profile through its existing GUI platform hint. Open a new chat if the host is still using an agent runtime that predates the hint. The automatic hint applies to direct Hermes chat sessions. To request these components from a group-room bot or a legacy hermes-webui agent, include the example below in its instructions.

## A complete reply

````markdown
Here are two ways to visit the museum.

```hermes-ui
{
  "version": 1,
  "blocks": [
    {
      "type": "card",
      "title": "Museum visit",
      "body": "Choose a day and how many people are coming.",
      "image": {"src": "/workspace/photos/museum-entrance.jpg", "alt": "Steps leading to the main entrance"},
      "layout": "imageLeading",
      "facts": [{"label": "Meeting point", "value": "Main entrance"}]
    },
    {
      "type": "table",
      "title": "Admission times",
      "columns": ["Day", "Time"],
      "rows": [["Friday", "16:00"], ["Saturday", "11:00"]]
    },
    {
      "type": "form",
      "title": "Your visit",
      "fields": [
        {"id": "day", "type": "choice", "label": "Day", "options": ["Friday", "Saturday"], "required": true},
        {"id": "guests", "type": "number", "label": "Guests", "required": true},
        {"id": "notes", "type": "text", "label": "Notes"}
      ],
      "submit": "Review answers"
    }
  ]
}
```
````

## Version 1

| Component | Required data | Optional data |
| --- | --- | --- |
| `card` | `title` and at least one of `body`, `facts` or `image` | Up to 12 label/value pairs. `layout` controls image placement. |
| `table` | `title`, 1–6 `columns`, 1–24 `rows` | A cell may be an empty string. Every row has one string for each column. |
| `form` | `title` and 1–8 `fields` | `submit` supplies the button label. Each field has a unique `id`, a `label`, a `type` and optional `required`. |

A card's `image` has a `src` and a descriptive `alt` of up to 512 characters. Use an actual HTTPS URL that serves the image bytes or an absolute path to a raster image on the Hermes host. Web images can come from an extensionless URL or a CDN endpoint with a query string. Supply a URL without embedded credentials. For a host file, use the path returned by Hermes, including its image extension. In a direct chat Hermex requests that file through the current server and session. Group-room file images use the sending member’s local Hermes Profile. Use an HTTPS image URL for a member on a different server. The title and image alone are sufficient for a card.

`imageTop` places the image above the text and is the default. `imageBottom` puts it below. `imageLeading` and `imageTrailing` place it on the reading-start and reading-end sides. If a side-by-side layout would leave too little room for the text, or the reader uses an accessibility text size, Hermex moves the photo above the text. For example, ask the agent to show the cover of a book beside a summary, or to place a photo above a location's opening hours. For a web photo, have the agent find the direct image URL using its available search tools. For a generated image, use the file path the tool returned.

Use string values for all visible content. Field IDs start with an ASCII letter and contain up to 48 ASCII letters, digits, underscores or hyphens. A `choice` field has 1–12 distinct options. Number fields accept a signed integer or a decimal with a point or comma. A missing required value or invalid number prevents the form action and identifies the field to correct.

One fence can contain up to eight blocks and 32 KiB of JSON. Hermex displays the original code block when a fence is malformed, oversized or uses an unknown version or component. Native controls become available when the assistant finishes its reply. User messages and ordinary code samples retain their usual presentation.

The document describes display data. The only form action adds validated text to the user's draft. The original Markdown stays in the transcript for history, copy and other clients.
