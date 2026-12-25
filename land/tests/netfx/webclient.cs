// Fetches a page with System.Net.WebClient. Exit 0 when the page came back and holds the words we expect.
using System;
using System.Net;
using System.Text.RegularExpressions;

class Web
{
    static string Chain(Exception ex)
    {
        string s = "";
        for (; ex != null; ex = ex.InnerException) s += (s == "" ? "" : " <- ") + ex.GetType().Name + ": " + ex.Message;
        return s;
    }

    static int Main(string[] args)
    {
        string url = args.Length > 0 ? args[0] : "https://example.com";
        try
        {
            ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072; // TLS 1.2
            using (var wc = new WebClient())
            {
                string page = wc.DownloadString(url);
                Console.WriteLine("WEB url={0} len={1} title={2}", url, page.Length, Regex.Match(page, "<title>(.*?)</title>").Groups[1].Value);
                return page.Contains("Example Domain") ? 0 : 2;
            }
        }
        catch (Exception ex)
        {
            Console.WriteLine("WEB url={0} exception {1}", url, Chain(ex));
            return 1;
        }
    }
}
