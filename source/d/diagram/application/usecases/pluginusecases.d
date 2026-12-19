/// Use cases: manage diagram type plugins.
module d.diagram.application.usecases.pluginusecases;

import std.algorithm : any, filter, startsWith;
import std.array : array;

import d.diagram.application.usecases.common;
import d.diagram.domain;
import d.diagram.ports;

class PluginUseCases : IManagePlugins
{
	private Repositories repos;
	private IEventPublisher events;
	private DiagramPlugin[] plugins;

	this(Repositories repos, IEventPublisher events)
	{
		this.repos = repos;
		this.events = events;
		reload();
	}

	void reload()
	{
		plugins = repos.plugins is null ? null : repos.plugins.loadAll();
		// the catalog holds all installed plugins so that existing diagrams
		// keep their shapes even if a plugin is disabled
		registerPlugins(plugins);
	}

	DiagramPlugin[] listPlugins()
	{
		return plugins.dup;
	}

	DiagramPlugin[] enabledPlugins()
	{
		return plugins.filter!(p => p.enabled).array;
	}

	DiagramPlugin getPlugin(string id)
	{
		foreach (p; plugins)
			if (p.id == id)
				return p;
		throw new NotFoundException("plugin", id);
	}

	DiagramPlugin installPlugin(DiagramPlugin plugin)
	{
		plugin.builtin = false;
		plugin.validate();
		foreach (p; plugins)
			if (p.id == plugin.id && p.builtin)
				throw new ValidationException("id", "error.pluginBuiltinId", plugin.id);
		immutable update = plugins.any!(p => p.id == plugin.id);
		repos.plugins.save(plugin);
		if (!update)
			repos.plugins.setEnabled(plugin.id, true);
		reload();
		events.emit(update ? "updated" : "installed", "plugin", plugin.id, plugin.name.get("en"));
		return getPlugin(plugin.id);
	}

	void uninstallPlugin(string id)
	{
		auto p = getPlugin(id);
		if (p.builtin)
			throw new ValidationException("id", "error.pluginBuiltin", id);
		repos.plugins.remove(id);
		reload();
		events.emit("deleted", "plugin", id, p.name.get("en"));
	}

	DiagramPlugin setEnabled(string id, bool enabled)
	{
		auto p = getPlugin(id);
		repos.plugins.setEnabled(id, enabled);
		reload();
		events.emit(enabled ? "enabled" : "disabled", "plugin", id, p.name.get("en"));
		return getPlugin(id);
	}

	PluginLoadError[] loadErrors()
	{
		return repos.plugins is null ? null : repos.plugins.loadErrors();
	}

	size_t usageCount(string id)
	{
		immutable prefix = id ~ ".";
		bool uses(const ref DiagramDocument d)
		{
			return d.shapes.any!(s => s.type.startsWith(prefix));
		}

		size_t n;
		foreach (d; repos.diagrams.findAll())
			if (uses(d.document))
				n++;
		foreach (t; repos.templates.findAll())
			if (uses(t.document))
				n++;
		return n;
	}
}
