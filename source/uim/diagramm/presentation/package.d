/// Presentation layer: web UI, REST API, HTTP plumbing, CLI and desktop shell.
module uim.diagramm.presentation;

public import uim.diagramm.presentation.cli;
public import uim.diagramm.presentation.http;
public import uim.diagramm.presentation.rest;
public import uim.diagramm.presentation.web;

version (DiagrammDesktop) public import uim.diagramm.presentation.webview;
