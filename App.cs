using Microsoft.Maui.Controls;

namespace MauiWindowsTrimRepro;

public class App : Application
{
	protected override Window CreateWindow(IActivationState? activationState)
		=> new(new ProbePage());
}
