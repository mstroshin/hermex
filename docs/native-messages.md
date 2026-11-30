# Native messages in this fork

Ask your Hermes agent to compare two options in a native table, or to prepare a form you can fill in. Each component appears inside the assistant's reply alongside its ordinary Markdown. Direct chats and group-room member replies use the same components. A form prepares a reply in the current chat or room thread's composer. You can edit the answers, add an attachment and press Send.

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
| `card` | `title` and either `body` or `facts` | Up to 12 label/value pairs |
| `table` | `title`, 1–6 `columns`, 1–24 `rows` | A cell may be an empty string. Every row has one string for each column. |
| `form` | `title` and 1–8 `fields` | `submit` supplies the button label. Each field has a unique `id`, a `label`, a `type` and optional `required`. |

Use string values for all visible content. Field IDs start with an ASCII letter and contain up to 48 ASCII letters, digits, underscores or hyphens. A `choice` field has 1–12 distinct options. Number fields accept a signed integer or a decimal with a point or comma. A missing required value or invalid number prevents the form action and identifies the field to correct.

One fence can contain up to eight blocks and 32 KiB of JSON. Hermex displays the original code block when a fence is malformed, oversized or uses an unknown version or component. Native controls become available when the assistant finishes its reply. User messages and ordinary code samples retain their usual presentation.

The document describes display data. The only form action adds validated text to the user's draft. The original Markdown stays in the transcript for history, copy and other clients.
