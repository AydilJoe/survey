package chk;
import android.app.*;
import android.content.*;
import android.os.*;
public class Main extends Activity {
  @Override protected void onCreate(Bundle b) {
    super.onCreate(b);
    Intent i = getIntent();
    NotificationManager m = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
    m.createNotificationChannel(new NotificationChannel("c", "c", NotificationManager.IMPORTANCE_DEFAULT));
    String text = i.getStringExtra("text");
    String title = i.getStringExtra("title");
    m.notify((int) (System.currentTimeMillis() % 1000000), new Notification.Builder(this, "c")
      .setSmallIcon(android.R.drawable.ic_dialog_info).setContentTitle(title).setContentText(text)
      .setStyle(new Notification.BigTextStyle().bigText(text)).build());
    finish();
  }
}
