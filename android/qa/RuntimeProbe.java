import static org.lwjgl.glfw.GLFW.*;
import org.lwjgl.opengl.GL;
import static org.lwjgl.opengl.GL11.*;

public class RuntimeProbe {
    public static void main(String[] args) {
        System.out.println("Java " + Runtime.version());
        if (!glfwInit()) throw new IllegalStateException("GLFW init");
        long window = glfwCreateWindow(800, 400, "ObsidianX", 0, 0);
        if (window == 0) throw new IllegalStateException("GLFW window");
        glfwMakeContextCurrent(window);
        GL.createCapabilities();
        System.out.println(glGetString(GL_RENDERER));
        for (int i = 0; i < 5; i++) {
            glClearColor(0.09f, 0.04f, 0.17f, 1f);
            glClear(GL_COLOR_BUFFER_BIT);
            glfwSwapBuffers(window);
            glfwPollEvents();
        }
        System.out.println("OX-GL-OK " + Runtime.version().feature());
        System.out.flush();
        System.exit(0);
    }
}
