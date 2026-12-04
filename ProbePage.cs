using System.Diagnostics.CodeAnalysis;
using System.Reflection;
using System.Text;
using Microsoft.Maui.Controls;

namespace MauiWindowsTrimRepro;

// MAUI creates an item only after WinUI's {Binding}s have set all four properties it needs, so a count of 0
// means the bindings failed.
public class ProbePage : ContentPage
{
	static readonly string[] Items = ["one", "two", "three"];

	static int carouselItems;
	static int collectionItems;
	static int groupedItems;

	public ProbePage()
	{
		var groups = new List<Group> { new("A", Items), new("B", Items) };

		Content = new Grid
		{
			RowDefinitions =
			{
				new RowDefinition(140),
				new RowDefinition(140),
				new RowDefinition(220),
			},
			Children =
			{
				Place(new CarouselView { ItemsSource = Items, ItemTemplate = CreateTemplate(() => carouselItems++) }, 0),
				Place(new CollectionView { ItemsSource = Items, ItemTemplate = CreateTemplate(() => collectionItems++) }, 1),
				Place(new CollectionView
				{
					IsGrouped = true,
					ItemsSource = groups,
					ItemTemplate = CreateTemplate(() => groupedItems++),
					GroupHeaderTemplate = new DataTemplate(() => new Label { Text = "group" }),
				}, 2),
			},
		};

		Loaded += async (_, _) =>
		{
			await Task.Delay(TimeSpan.FromSeconds(10));
			WriteResultsAndExit();
		};
	}

	static View Place(View view, int row)
	{
		Grid.SetRow(view, row);
		return view;
	}

	static DataTemplate CreateTemplate(Action onRealized) => new(() =>
	{
		onRealized();
		return new Label();
	});

	static void WriteResultsAndExit()
	{
		var resultsPath = Environment.GetEnvironmentVariable("REPRO_RESULTS")
			?? Path.Combine(AppContext.BaseDirectory, "results.json");

		var json = new StringBuilder()
			.AppendLine("{")
			.AppendLine("  \"ran\": true,")
			.AppendLine($"  \"config\": \"{Configuration}\",")
			.AppendLine($"  \"collectionView2Switch\": \"{ReadCollectionView2Switch()}\",")
			.AppendLine($"  \"carousel\": {carouselItems},")
			.AppendLine($"  \"collection\": {collectionItems},")
			.AppendLine($"  \"grouped\": {groupedItems},")
			.AppendLine($"  \"itemTemplateContextProperties\": {ToJsonArray(ReadPropertyNames("ItemTemplateContext"))},")
			.AppendLine($"  \"groupTemplateContextProperties\": {ToJsonArray(ReadPropertyNames("GroupTemplateContext"))}")
			.AppendLine("}")
			.ToString();

		File.WriteAllText(resultsPath, json);
		Environment.Exit(0);
	}

#if REPRO_TRIM
	const string Trim = "trim=full";
#else
	const string Trim = "trim=none";
#endif
#if REPRO_LEGACY
	const string Legacy = "legacy=true";
#else
	const string Legacy = "legacy=false";
#endif
#if REPRO_WORKAROUND
	const string Workaround = "workaround=true";
#else
	const string Workaround = "workaround=false";
#endif
	const string Configuration = Trim + ";" + Legacy + ";" + Workaround;

	static string ReadCollectionView2Switch()
		=> AppContext.TryGetSwitch("Microsoft.Maui.RuntimeFeature.IsWindowsCollectionView2HandlerEnabled", out var enabled)
			? enabled.ToString()
			: "unset";

	// The name is assembled at run time so ILLink cannot see which type is read and root its properties;
	// reflecting over typeof(...) would hide the bug.
	[UnconditionalSuppressMessage("Trimming", "IL2057", Justification = "The probe hides the type from ILLink on purpose; rooting it would hide the bug.")]
	[UnconditionalSuppressMessage("Trimming", "IL2075", Justification = "The probe hides the type from ILLink on purpose; rooting it would hide the bug.")]
	static string[] ReadPropertyNames(string typeName)
	{
		var fullName = string.Join(".", new[] { "Microsoft", "Maui", "Controls", "Platform", typeName }) + ", Microsoft.Maui.Controls";
		var type = Type.GetType(fullName);
		if (type is null)
		{
			return ["<type removed>"];
		}

		return type.GetProperties(BindingFlags.Public | BindingFlags.Instance).Select(static p => p.Name).Order(StringComparer.Ordinal).ToArray();
	}

	static string ToJsonArray(string[] values) => "[" + string.Join(", ", values.Select(static v => $"\"{v}\"")) + "]";

	sealed class Group(string name, string[] items) : List<string>(items)
	{
		public string Name { get; } = name;
	}
}
