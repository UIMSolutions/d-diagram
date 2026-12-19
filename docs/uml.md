# Diagramm – UML

## Komponenten

```mermaid
flowchart LR
  subgraph presentation
    web[web: WebController, i18n, Diet views]
    rest[rest: DiagrammApi]
    http[http: Middleware, Health, Fehlerseiten]
    cli[cli]
    wv[webview: Desktop]
  end
  subgraph application
    uc[usecases: Person-, Project-, DiagramUseCases]
    svc[services: Statistics, SvgRenderer, DemoData]
  end
  subgraph ports
    pin[usecases / services]
    pout[repositories / storages / messaging]
  end
  subgraph domain
    ent[entities: Person, Project, Diagram]
    typ[types: DiagramDocument, Shape, Edge]
    dsv[services: geometry, templates]
  end
  subgraph persistence
    repo[MemoryRepository, FileRepository]
    st[JsonFileStorage, MemoryStorage]
  end
  subgraph infrastructure
    cfg[configuration] 
    sec[security]
    bus[InProcessEventBus]
  end
  web --> pin
  rest --> pin
  pin -.implemented by.-> uc
  uc --> pout
  uc --> ent
  svc --> dsv
  repo -.implements.-> pout
  repo --> st
  bus -.implements.-> pout
  wv --> web
```

## Domänenklassen

```mermaid
classDiagram
  class Person {
    id
    firstName
    lastName
    rank
    jobTitle
    organization
    email
    phone
    notes
    displayName()
    validate()
  }
  class Project {
    id
    name
    code
    description
    status: ProjectStatus
    startDate
    endDate
    leadId
    memberIds[]
    forgetPerson(id)
    validate()
  }
  class Diagram {
    id
    projectId
    name
    description
    ownerId
    revision
    replaceDocument(doc, expectedRevision)
    validate()
  }
  class DiagramDocument {
    background
    grid
    gridSize
    bounds()
    dropDanglingEdges()
    validate()
  }
  class Shape {
    id
    kind: ShapeKind
    x, y, w, h
    text
    fill, stroke, strokeWidth, dashed
    textColor, fontSize, bold, italic
    opacity
    link
  }
  class Edge {
    id
    sourceId
    targetId
    label
    routing: EdgeRouting
    startArrow, endArrow: ArrowHead
    stroke, strokeWidth, dashed, fontSize
  }
  Project "1" o-- "*" Diagram
  Project "*" --> "0..1" Person : lead
  Project "*" --> "*" Person : members
  Diagram "*" --> "0..1" Person : owner
  Diagram *-- DiagramDocument
  DiagramDocument *-- "*" Shape
  DiagramDocument *-- "*" Edge
  Edge --> Shape : source
  Edge --> Shape : target
```

## Sequenz: Diagramm speichern

```mermaid
sequenceDiagram
  participant E as editor.js
  participant W as WebController
  participant U as DiagramUseCases
  participant D as Diagram
  participant R as FileRepository
  E->>W: POST /diagrams/{id}/content {revision, document}
  W->>U: saveDocument(id, document, revision)
  U->>R: findById(id)
  U->>D: replaceDocument(document, revision)
  alt Revision veraltet
    D-->>U: ConflictException
    U-->>W: ConflictException
    W-->>E: 409 {error}
  else ok
    D->>D: validate(), revision++
    U->>R: save(diagram)
    W-->>E: 200 {revision}
  end
```
