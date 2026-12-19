/// Presentation layer: web UI, REST API, HTTP plumbing, CLI and desktop shell.
module d.diagram.presentation;

public import d.diagram.presentation.cli;
public import d.diagram.presentation.http;
public import d.diagram.presentation.rest;
public import d.diagram.presentation.web;

version (DiagrammDesktop) public import d.diagram.presentation.webview;
