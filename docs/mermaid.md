simplified user journey
```mermaid

flowchart TD
    A[Open Tuklas Lokal] --> B[Discover Screen]
    B --> C[Enter place name]
    C --> D[Submit Search]
    D --> E[Loading State]
    E --> F{API Result}
    F -->|Results| G[Display Place Results]
    F -->|Empty| H[Empty State]
    F -->|Failure| I[Error State]
    I --> J[Retry]
    J --> D
    G --> K[Show Geoapify Attribution]
```