using AgyPager.Core;
using Xunit;

namespace AgyPager.Core.Tests;

public sealed class PromptDispatcherTests
{
    [Fact]
    public void ParseStreamJsonLine_ExtractsConversationStepAndDelta()
    {
        var parsed = PromptDispatcher.ParseStreamJsonLine(
            "{\"conversationId\":\"conv-99\",\"step\":\"Running tests\",\"delta\":\"All passed\"}");

        Assert.NotNull(parsed);
        Assert.Equal("conv-99", parsed!.Value.ConversationId);
        Assert.Equal("Running tests", parsed.Value.Step);
        Assert.Equal("All passed", parsed.Value.Text);
    }

    [Fact]
    public async Task DispatchAsync_EmptyPrompt_Throws()
    {
        var dispatcher = new PromptDispatcher("agy");
        await Assert.ThrowsAsync<ArgumentException>(() =>
            dispatcher.DispatchAsync(new PromptDispatchRequest("new", "   "), _ => { }));
    }

    [Fact]
    public void TaskCatalog_ApplyPromptProgress_TransitionsToSucceeded()
    {
        var catalog = new TaskCatalog();
        catalog.ApplyPromptProgress(new PromptProgressEvent("cli-1", LatestStep: "Thinking"));
        Assert.Equal(AgentLifecycle.Running, catalog.Tasks[0].Lifecycle);

        catalog.ApplyPromptProgress(new PromptProgressEvent(
            "cli-1",
            AssistantMessage: "Done!",
            IsFinished: true,
            DidFail: false));
        Assert.Equal(AgentLifecycle.Succeeded, catalog.Tasks[0].Lifecycle);
        Assert.Equal("Done!", catalog.Tasks[0].LastAssistantMessage);
        Assert.True(catalog.Tasks[0].IsUnread);
    }
}
