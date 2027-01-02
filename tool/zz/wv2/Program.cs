using System.Net; using Microsoft.Web.WebView2.Core; using Microsoft.Web.WebView2.WinForms;
static class P { [STAThread] static void Main(string[] a) {
  var l = new HttpListener(); l.Prefixes.Add("http://127.0.0.1:8125/"); l.Start();
  new Thread(() => { while (true) { var c = l.GetContext(); var f = c.Request.Url.AbsolutePath.Trim('/'); var p = f == "hls.min.js" ? "assets/js/hls.min.js" : "tool/zz/cr/" + f;
    if (f == "" || !File.Exists(p)) { c.Response.StatusCode = 404; c.Response.Close(); continue; } var b = File.ReadAllBytes(p); c.Response.ContentType = f.EndsWith("html") ? "text/html" : "text/javascript"; c.Response.OutputStream.Write(b); c.Response.Close(); } }) { IsBackground = true }.Start();
  var w = new Form(); var v = new WebView2 { Dock = DockStyle.Fill }; w.Controls.Add(v);
  w.Load += async (_, _) => { try {
    var e = await CoreWebView2Environment.CreateAsync(null, Path.Combine(Path.GetTempPath(), "wv"), new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required --disable-features=HardwareMediaKeyHandling"));
    Console.WriteLine("ZZ webview2 " + e.BrowserVersionString); await v.EnsureCoreWebView2Async(e);
    v.CoreWebView2.Navigate("http://127.0.0.1:8125/wv.html?src=" + Uri.EscapeDataString("https://storage.googleapis.com/shaka-demo-assets/angel-one-widevine-hls/hls.m3u8"));
    for (int i = 0; i < 60; i++) { await Task.Delay(1000); var r = await v.CoreWebView2.ExecuteScriptAsync("JSON.stringify(window.result)"); if (r != "null" && r != "\"null\"") { Console.WriteLine("ZZ " + r); break; } }
  } catch (Exception x) { Console.WriteLine("ZZ " + x); } Application.Exit(); };
  Application.Run(w); } }
