#if REPRO_WORKAROUND
using System.Diagnostics.CodeAnalysis;
using System.Runtime.CompilerServices;

namespace MauiWindowsTrimRepro;

// The fix leg: roots the properties that WinUI reads by reflection, which ILLink cannot see.
static class ReflectionRoots
{
	[ModuleInitializer]
	[DynamicDependency(DynamicallyAccessedMemberTypes.PublicProperties, typeof(Microsoft.Maui.Controls.Platform.ItemTemplateContext))]
	[DynamicDependency(DynamicallyAccessedMemberTypes.PublicProperties, "Microsoft.Maui.Controls.Platform.GroupTemplateContext", "Microsoft.Maui.Controls")]
	internal static void KeepTheReflectedTypes()
	{
	}
}
#endif
