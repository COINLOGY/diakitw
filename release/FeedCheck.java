package app.diakitw;
import java.nio.file.*;
import org.json.JSONObject;
public class FeedCheck {
 public static void main(String[] args) throws Exception {
  String text=Files.readString(Path.of(args[0]));
  if(args.length>1 && args[1].equals("current-feed")){
   // The 1.1.x line publishes only the current preview, so the check states the
   // rule instead of a fixed version: an installed client sees a newer build and
   // the current release does not offer itself.
   String channel=new JSONObject(text).getJSONArray("releases").getJSONObject(0).getString("channel");
   String other=channel.equals("stable")?"preview":"stable";
   Updates.Release offer=Updates.select(text,channel,"1.0.1",101);
   if(offer==null||offer.build<=101)throw new AssertionError("1.0.1 must see a newer release");
   Updates.Release from102=Updates.select(text,channel,"1.0.2",102);
   if(from102==null||from102.build<=102)throw new AssertionError("1.0.2 must see a newer release");
   Updates.Release from105=Updates.select(text,channel,"1.0.5",105);
   if(from105==null||from105.build<=105)throw new AssertionError("1.0.5 must see a newer release");
   if(Updates.select(text,channel,offer.version,offer.build)!=null)throw new AssertionError("current must not self-offer");
   if(Updates.select(text,other,"1.0.1",101)!=null)throw new AssertionError("no offer in other v2 channel");
   System.out.println("Android production parser sees "+offer.version+"/"+offer.build+" from older clients; current -> none PASS");return;
  }
  String installedVersion=args.length>1?"0.5.3":"1.0.1";int installedBuild=args.length>1?53:101;
  Updates.Release r=Updates.select(text,"preview",installedVersion,installedBuild);
  if(args.length>1) {if(r==null||!r.version.equals("0.5.4"))throw new AssertionError("old fixture must offer");}
  else if(r!=null)throw new AssertionError("current must not offer");
  if(Updates.select(text,"stable",installedVersion,installedBuild)!=null)throw new AssertionError("no stable release");
  System.out.println("Android actual shared manifest PASS: "+(args.length>1?"0.5.3 fixture offers 0.5.4":"0.5.4 no offer"));
 }
}
