import { watch } from "./fresh"; import { createRoot } from "react-dom/client"; import "./styles.css"; import App from "./App";
watch(); createRoot(document.getElementById("root")!).render(<App />);
