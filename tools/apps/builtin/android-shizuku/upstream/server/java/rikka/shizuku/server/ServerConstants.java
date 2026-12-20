// Modified for the embedded runtime: isolate the embedded owner from the external Shizuku manager.
// Modified by Anima-Bot: use the fork's Android package as the default owner.
package rikka.shizuku.server;

public class ServerConstants {

    public static final int MANAGER_APP_NOT_FOUND = 50;

    public static final String MANAGER_APPLICATION_ID = System.getProperty("animabot.shizuku.manager", "com.animabot");
}
