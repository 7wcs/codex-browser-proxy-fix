using System;
using System.IO;
using System.Diagnostics;
using System.Text;
class ProxyNodeRepl {
  static string Quote(string s) {
    var b=new StringBuilder("\""); int n=0;
    foreach(char c in s) { if(c=='\\') {n++;continue;} if(c=='"') {b.Append('\\',n*2+1);b.Append(c);n=0;continue;} b.Append('\\',n);n=0;b.Append(c); }
    b.Append('\\',n*2);b.Append('"');return b.ToString();
  }
  static int Main(string[] args) {
    try {
      string config=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"launcher-settings.txt");
      string[] settings=File.ReadAllLines(config);
      if(settings.Length<2) throw new Exception("Launcher settings missing.");
      Uri proxy;
      if(!Uri.TryCreate(settings[0],UriKind.Absolute,out proxy) || proxy.Scheme!="http" || !proxy.IsLoopback || proxy.UserInfo.Length!=0) throw new Exception("Only credential-free loopback HTTP proxies supported.");
      string node=Environment.GetEnvironmentVariable("NODE_REPL_NODE_PATH");
      string target=String.IsNullOrEmpty(node)?settings[1]:Path.Combine(Path.GetDirectoryName(Path.GetFullPath(node)),"node_repl.exe");
      target=Path.GetFullPath(target);
      string prefix=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"WindowsApps")+Path.DirectorySeparatorChar;
      if(!target.StartsWith(prefix+"OpenAI.Codex_",StringComparison.OrdinalIgnoreCase) || !File.Exists(target)) throw new Exception("Expected official packaged node_repl executable not found; refusing fallback.");
      bool selftest=args.Length>=1 && args[0]=="--proxy-launcher-self-test";
      var start=new ProcessStartInfo(target);
      start.UseShellExecute=false;start.CreateNoWindow=true;
      start.RedirectStandardInput=true;start.RedirectStandardOutput=true;start.RedirectStandardError=true;
      start.EnvironmentVariables["NODE_USE_ENV_PROXY"]="1";
      start.EnvironmentVariables["HTTP_PROXY"]=settings[0];
      start.EnvironmentVariables["HTTPS_PROXY"]=settings[0];
      string exclusions=start.EnvironmentVariables["NO_PROXY"]??"";
      foreach(string host in new[]{"localhost","127.0.0.1","::1"}) if(Array.IndexOf(exclusions.Split(','),host)<0) exclusions=exclusions.Length==0?host:exclusions+","+host;
      start.EnvironmentVariables["NO_PROXY"]=exclusions;
      if(selftest) {
        start.FileName=Path.Combine(Path.GetDirectoryName(target),"node.exe");
        start.Arguments="-e "+Quote("console.log(JSON.stringify({proxyEnabled:process.env.NODE_USE_ENV_PROXY,proxyConfigured:!!process.env.HTTPS_PROXY,args:process.argv.slice(1)}))");
        start.Arguments+=" --";
        for(int i=1;i<args.Length;i++) start.Arguments+=" "+Quote(args[i]);
      } else { var b=new StringBuilder();foreach(string arg in args){if(b.Length>0)b.Append(' ');b.Append(Quote(arg));}start.Arguments=b.ToString(); }
      using(var process=Process.Start(start)){
        var output=process.StandardOutput.BaseStream.CopyToAsync(Console.OpenStandardOutput());
        var error=process.StandardError.BaseStream.CopyToAsync(Console.OpenStandardError());
        var inputThread=new System.Threading.Thread(()=>{
          try {var source=Console.OpenStandardInput();var dest=process.StandardInput.BaseStream;int value;
            while((value=source.ReadByte())>=0){dest.WriteByte((byte)value);if(value==10)dest.Flush();}
            dest.Flush();process.StandardInput.Close();
          } catch(System.IO.IOException) {} catch(ObjectDisposedException) {}
        });
        inputThread.IsBackground=true;inputThread.Start();
        process.WaitForExit();System.Threading.Tasks.Task.WaitAll(output,error);return process.ExitCode;
      }
    } catch(Exception e) {Console.Error.WriteLine("Proxy launcher: "+e.Message);return 1;}
  }
}
