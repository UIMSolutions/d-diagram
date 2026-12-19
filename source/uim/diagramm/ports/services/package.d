/// Driving ports for application services.
module uim.diagramm.ports.services;

import uim.diagramm.application.dtos;
import uim.diagramm.domain.entities : Diagram;

/// Read-only overview data (dashboard, health).
interface IStatisticsService
{
	DashboardDto dashboard();
}

/// Renders diagrams for export and previews.
interface IDiagramRenderer
{
	/// Complete standalone SVG document.
	string toSvg(const ref Diagram d, double padding = 20);
}
